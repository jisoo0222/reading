-- community.sql이 만든 친구 관계와 차단을 앱의 친구 찾기에 연결해요.
begin;

create or replace function public.ddok_social_lock_pair(a uuid,b uuid)
returns void language sql set search_path='' as $$
 select pg_advisory_xact_lock(hashtextextended(least(a::text,b::text)||':'||greatest(a::text,b::text),0))
$$;

create or replace function public.ddok_social_lock_block()
returns trigger language plpgsql set search_path='' as $$
begin
 perform public.ddok_social_lock_pair(new.user_id,new.blocked_id);
 return new;
end $$;

drop trigger if exists ddok_lock_friendship_on_block on public.ddok_blocks;
create trigger ddok_lock_friendship_on_block before insert on public.ddok_blocks
for each row execute function public.ddok_social_lock_block();

create or replace function public.ddok_social(p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();peer uuid;q text;result jsonb;edge record;own_type text;
begin
 if u is null or not exists(select 1 from auth.users where id=u) then raise exception 'login_required' using errcode='42501';end if;
 if exists(select 1 from public.ddok_account_closures where user_id=u) then raise exception 'account_deleting' using errcode='42501';end if;
 if not exists(select 1 from public.ddok_eligibility where user_id=u) then raise exception 'age_confirmation_required' using errcode='42501';end if;

 if p_action='list' then
  with people as (
   select distinct on (p.id) p.id,p.nickname,case when p.discoverable then p.reading_type end as type,
    case when f.accepted then 'friend' when f.recipient=u then 'received' else 'sent' end as relation
   from public.ddok_friendships f
   join public.profiles p on p.id=case when f.requester=u then f.recipient else f.requester end
   where (f.requester=u or f.recipient=u) and not public.ddok_pair_blocked(u,p.id)
    and not exists(select 1 from public.ddok_account_closures c where c.user_id=p.id)
   order by p.id,f.accepted desc,f.created_at
  )
  select jsonb_build_object(
   'friends',coalesce(jsonb_agg(to_jsonb(p) order by p.nickname,p.id) filter(where p.relation='friend'),'[]'),
   'incoming',coalesce(jsonb_agg(to_jsonb(p) order by p.nickname,p.id) filter(where p.relation='received'),'[]'),
   'outgoing',coalesce(jsonb_agg(to_jsonb(p) order by p.nickname,p.id) filter(where p.relation='sent'),'[]'))
  into result from people p;
  return result;
 elsif p_action='recommend' then
  select p.reading_type into own_type
  from public.profiles p join public.member_settings m on m.id=p.id
  where p.id=u and m.onboarded and p.reading_type ~ '^[FS][AE][DW][IJ]$';
  if own_type is null then return jsonb_build_object('users','[]'::jsonb,'type',null);end if;
  with scored as (
   select p.id,p.nickname,p.reading_type as type,'none' as relation,s.shared,s.priority
   from public.profiles p
   cross join lateral (
    select count(*)::int as shared,coalesce(sum(case when axis in (1,4) then 2 else 1 end),0)::int as priority
    from generate_series(1,4) axis
    where substr(p.reading_type,axis,1)=substr(own_type,axis,1)
   ) s
   where p.id<>u and p.discoverable and p.reading_type ~ '^[FS][AE][DW][IJ]$'
    and s.shared>0 and not public.ddok_pair_blocked(u,p.id)
    and exists(select 1 from public.ddok_eligibility e where e.user_id=p.id)
    and exists(select 1 from public.member_settings m where m.id=p.id and m.onboarded)
    and not exists(select 1 from public.ddok_account_closures c where c.user_id=p.id)
    and not exists(select 1 from public.ddok_friendships f
     where (f.requester=u and f.recipient=p.id) or (f.requester=p.id and f.recipient=u))
   order by s.shared desc,s.priority desc,p.nickname,p.id
   limit 6
  )
  select jsonb_build_object('type',own_type,'users',coalesce(jsonb_agg(
   jsonb_build_object('id',p.id,'nickname',p.nickname,'type',p.type,'relation',p.relation)
   order by p.shared desc,p.priority desc,p.nickname,p.id),'[]'::jsonb))
  into result from scored p;
  return result;
 elsif p_action='search' then
  q:=lower(trim(coalesce(p_data->>'query','')));
  if char_length(q) not between 1 and 10 then return jsonb_build_object('users','[]'::jsonb);end if;
  select jsonb_build_object('users',coalesce(jsonb_agg(to_jsonb(p) order by p.exact desc,p.nickname,p.id),'[]') ) into result
  from (
   select p.id,p.nickname,p.reading_type as type,lower(p.nickname)=q as exact,
    coalesce(f.relation,'none') as relation
   from public.profiles p
   left join lateral (
    select case when f.accepted then 'friend' when f.recipient=u then 'received' else 'sent' end as relation
    from public.ddok_friendships f where (f.requester=u and f.recipient=p.id) or (f.requester=p.id and f.recipient=u)
    order by f.accepted desc,f.created_at limit 1
   ) f on true
   where p.id<>u and p.discoverable and position(q in lower(p.nickname))>0 and not public.ddok_pair_blocked(u,p.id)
    and exists(select 1 from public.ddok_eligibility e where e.user_id=p.id)
    and exists(select 1 from public.member_settings ms where ms.id=p.id and ms.onboarded)
    and not exists(select 1 from public.ddok_account_closures c where c.user_id=p.id)
   order by exact desc,p.nickname,p.id limit 20
  ) p;
  return result;
 end if;

 if p_action is null or p_action not in ('request','accept','decline','cancel','remove') then raise exception 'unknown_action' using errcode='22023';end if;
 peer:=(p_data->>'id')::uuid;
 if peer is null or peer=u then raise exception 'invalid_target' using errcode='22023';end if;
 perform public.ddok_social_lock_pair(u,peer);
 if not exists(select 1 from auth.users where id=peer) or public.ddok_pair_blocked(u,peer)
  or exists(select 1 from public.ddok_account_closures where user_id=peer) then
  raise exception 'friend_unavailable' using errcode='42501';
 end if;

 if p_action='request' then
  select f.requester,f.accepted into edge from public.ddok_friendships f
  where (f.requester=u and f.recipient=peer) or (f.requester=peer and f.recipient=u)
  order by f.accepted desc,f.created_at limit 1;
  if found then
   return jsonb_build_object('relation',case when edge.accepted then 'friend' when edge.requester=u then 'sent' else 'received' end);
  end if;
  if not exists(select 1 from public.profiles p join public.member_settings ms on ms.id=p.id
   join public.ddok_eligibility e on e.user_id=p.id where p.id=peer and p.discoverable and ms.onboarded) then
   raise exception 'friend_unavailable' using errcode='42501';
  end if;
  insert into public.ddok_friendships(requester,recipient) values(u,peer);
  return jsonb_build_object('relation','sent');
 elsif p_action='accept' then
  update public.ddok_friendships set accepted=true where requester=peer and recipient=u;
  if not found then raise exception 'friend_request_unavailable' using errcode='42501';end if;
  return jsonb_build_object('relation','friend');
 elsif p_action='decline' then
  delete from public.ddok_friendships where requester=peer and recipient=u and not accepted;
 elsif p_action='cancel' then
  delete from public.ddok_friendships where requester=u and recipient=peer and not accepted;
 else
  delete from public.ddok_friendships where accepted and ((requester=u and recipient=peer) or (requester=peer and recipient=u));
 end if;
 return jsonb_build_object('removed',found);
end $$;

revoke all on function public.ddok_social_lock_pair(uuid,uuid),public.ddok_social_lock_block(),public.ddok_social(text,jsonb) from public,anon,authenticated;
grant execute on function public.ddok_social(text,jsonb) to authenticated;

commit;
