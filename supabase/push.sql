-- community.sql, social.sql, reading-comments.sql 적용 후 실행해요.
begin;

create table if not exists public.ddok_push_devices (
 installation uuid primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 token_hash bytea not null check (octet_length(token_hash)=32),
 kinds text[] not null,
 last_seen_at timestamptz not null default now()
);
create index if not exists ddok_push_devices_user on public.ddok_push_devices(user_id);

create table if not exists public.ddok_push_jobs (
 id bigint generated always as identity primary key,
 installation uuid not null references public.ddok_push_devices(installation) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 actor_id uuid not null references auth.users(id) on delete cascade,
 kind text not null,
 event_key text not null,
 created_at timestamptz not null default now(),
 unique(installation,kind,event_key)
);
create index if not exists ddok_push_jobs_device on public.ddok_push_jobs(installation,id);
create table if not exists public.ddok_friend_alerts (
 id uuid primary key default gen_random_uuid(),
 recipient_id uuid not null references auth.users(id) on delete cascade,
 actor_id uuid not null references auth.users(id) on delete cascade,
 kind text not null check(kind in ('friend_request','friend_accepted')),
 event_key text not null,
 created_at timestamptz not null default now(),
 seen_at timestamptz,
 unique(recipient_id,kind,event_key)
);
create index if not exists ddok_friend_alerts_recipient on public.ddok_friend_alerts(recipient_id,created_at desc);
-- 앱 알림 목록에 내 글의 댓글과 좋아요도 남겨요. target은 알림을 누르면 열 글이에요.
alter table public.ddok_friend_alerts add column if not exists target text;
alter table public.ddok_friend_alerts drop constraint if exists ddok_friend_alerts_kind_check;
alter table public.ddok_friend_alerts add constraint ddok_friend_alerts_kind_check
 check(kind in ('friend_request','friend_accepted','post_comment','post_like'));
alter table public.ddok_push_devices enable row level security;
alter table public.ddok_push_jobs enable row level security;
alter table public.ddok_friend_alerts enable row level security;
revoke all on public.ddok_push_devices,public.ddok_push_jobs,public.ddok_friend_alerts from public,anon,authenticated;

create or replace function public.ddok_push_device(p_installation uuid,p_token text,p_kinds text[])
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); token_digest bytea;
begin
 if u is null or p_installation is null or not exists(select 1 from auth.users where id=u)
  or exists(select 1 from public.ddok_account_closures where user_id=u) then
  raise exception 'login_required' using errcode='42501';
 end if;
 if p_token is null then
  delete from public.ddok_push_devices where installation=p_installation and user_id=u;
  return jsonb_build_object('ok',true);
 end if;
 if p_token !~ '^[A-Za-z0-9_-]{43}$' or p_kinds is null
  or cardinality(p_kinds)>7 or array_position(p_kinds,null) is not null
  or not p_kinds <@ array['reading_comment','post_comment','post_like','friend_request','friend_accepted','book_mate_request','book_mate_accepted'] then
  raise exception 'invalid_notification_device' using errcode='22023';
 end if;
 if not exists(select 1 from public.member_settings where id=u and onboarded) then
  raise exception 'login_required' using errcode='42501';
 end if;
 token_digest:=pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'));
 insert into public.ddok_push_devices(installation,user_id,token_hash,kinds) values(p_installation,u,token_digest,p_kinds)
 on conflict(installation) do update set user_id=excluded.user_id,token_hash=excluded.token_hash,kinds=excluded.kinds,last_seen_at=now()
 where public.ddok_push_devices.token_hash=excluded.token_hash or public.ddok_push_devices.user_id=u;
 if not found then raise exception 'invalid_notification_device' using errcode='42501';end if;
 delete from public.ddok_push_jobs where installation=p_installation and (user_id<>u or kind<>all(p_kinds));
 return jsonb_build_object('ok',true);
end $$;

create or replace function public.ddok_enqueue_push()
returns trigger language plpgsql security definer set search_path='' as $$
declare recipient uuid; actor uuid; kind text; event_key text; target_post text;
begin
 if tg_table_name='ddok_reading_comments' then
  recipient:=new.recipient_id; actor:=new.author_id; kind:='reading_comment'; event_key:=new.id::text;
 elsif tg_table_name='ddok_book_mate_requests' then
  if tg_op='DELETE' then
   delete from public.ddok_push_jobs j where j.event_key=old.id::text and j.kind in ('book_mate_request','book_mate_accepted');
   return old;
  elsif tg_op='UPDATE' then
   if not new.accepted or old.accepted then return new;end if;
   delete from public.ddok_push_jobs j where j.event_key=new.id::text and j.kind='book_mate_request';
   recipient:=new.requester;actor:=new.recipient;kind:='book_mate_accepted';
  else
   recipient:=new.recipient;actor:=new.requester;kind:='book_mate_request';
  end if;
  event_key:=new.id::text;
 elsif tg_table_name='ddok_friendships' then
  if tg_op='UPDATE' then
   if not new.accepted or old.accepted then return new;end if;
   recipient:=new.requester; actor:=new.recipient; kind:='friend_accepted';
  else
   if new.accepted then return new;end if;
   recipient:=new.recipient; actor:=new.requester; kind:='friend_request';
  end if;
  event_key:=actor::text||':'||new.created_at::text;
 elsif tg_table_name='ddok_post_likes' then
  select p.author_id into recipient from public.ddok_posts p where p.id=new.post_id and not p.hidden;
  actor:=new.user_id; kind:='post_like'; event_key:=new.post_id::text||':'||new.user_id::text; target_post:=new.post_id::text;
 elsif tg_table_name='ddok_comments' then
  if new.hidden then return new;end if;
  select coalesce(parent.author_id,post.author_id) into recipient from public.ddok_posts post
  left join public.ddok_comments parent on parent.id=new.parent_id and not parent.hidden
  where post.id=new.post_id and not post.hidden;
  actor:=new.author_id; kind:='post_comment'; event_key:=new.id::text; target_post:=new.post_id::text;
 end if;
 if recipient is null or recipient=actor or public.ddok_pair_blocked(actor,recipient) then return new;end if;
 if kind in ('friend_request','friend_accepted','post_comment','post_like') then
  insert into public.ddok_friend_alerts(recipient_id,actor_id,kind,event_key,target)
  values(recipient,actor,kind,event_key,target_post) on conflict do nothing;
 end if;
 -- 휴대폰 알림을 만들지 못해도 댓글·코멘트·신청 저장은 그대로 진행해요.
 begin
  insert into public.ddok_push_jobs(installation,user_id,actor_id,kind,event_key)
  select d.installation,recipient,actor,kind,event_key from public.ddok_push_devices d
  where d.user_id=recipient and kind=any(d.kinds) and d.last_seen_at>=now()-interval '30 days'
  on conflict on constraint ddok_push_jobs_installation_kind_event_key_key do nothing;
 exception when others then
  raise warning 'ddok_enqueue_push skipped: %',sqlerrm;
 end;
 return new;
end $$;

drop trigger if exists ddok_push_reading_comment on public.ddok_reading_comments;
create trigger ddok_push_reading_comment after insert on public.ddok_reading_comments
 for each row execute function public.ddok_enqueue_push();
drop trigger if exists ddok_push_post_comment on public.ddok_comments;
create trigger ddok_push_post_comment after insert on public.ddok_comments
 for each row execute function public.ddok_enqueue_push();
drop trigger if exists ddok_push_post_like on public.ddok_post_likes;
create trigger ddok_push_post_like after insert on public.ddok_post_likes
 for each row execute function public.ddok_enqueue_push();
drop trigger if exists ddok_push_friend_request on public.ddok_friendships;
create trigger ddok_push_friend_request after insert or update of accepted on public.ddok_friendships
 for each row execute function public.ddok_enqueue_push();
drop trigger if exists ddok_push_book_mate on public.ddok_book_mate_requests;
create trigger ddok_push_book_mate after insert or update of accepted or delete on public.ddok_book_mate_requests
 for each row execute function public.ddok_enqueue_push();

create or replace function public.ddok_friend_notifications(p_action text,p_id uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); result jsonb;
begin
 if u is null or exists(select 1 from public.ddok_account_closures where user_id=u) then
  raise exception 'login_required' using errcode='42501';
 end if;
 if p_action='seen' or p_action='seen_all' then
  update public.ddok_friend_alerts n set seen_at=coalesce(n.seen_at,now())
  where n.recipient_id=u and n.seen_at is null and (p_action='seen_all' or n.id=p_id)
   and not public.ddok_pair_blocked(u,n.actor_id);
  return jsonb_build_object('ok',p_action='seen_all' or found);
 elsif p_action='list' or p_action='list_all' then
  -- 'list'는 친구 알림만, 'list_all'은 커뮤니티 알림까지 보여 줘요.
  select coalesce(jsonb_agg(to_jsonb(alert) order by alert.created_at desc),'[]') into result
  from (
   select n.id,n.kind,n.created_at,n.seen_at,coalesce(p.nickname,'독자') as actor_name,n.target
   from public.ddok_friend_alerts n
   left join public.profiles p on p.id=n.actor_id
   where n.recipient_id=u and not public.ddok_pair_blocked(u,n.actor_id)
    and (p_action='list_all' or n.kind in ('friend_request','friend_accepted'))
    and not exists(select 1 from public.ddok_account_closures c where c.user_id=n.actor_id)
   order by n.created_at desc,n.id limit 50
  ) alert;
  return result;
 end if;
 raise exception 'unknown_action' using errcode='22023';
end $$;

create or replace function public.ddok_device_notifications(p_installation uuid,p_token text,p_ack text[] default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare device public.ddok_push_devices; result jsonb;
begin
 if p_token is null or p_token !~ '^[A-Za-z0-9_-]{43}$' or cardinality(p_ack)>40 then
  raise exception 'invalid_notification_device' using errcode='42501';
 end if;
 select * into device from public.ddok_push_devices d
 where d.installation=p_installation and d.token_hash=pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'))
  and not exists(select 1 from public.ddok_account_closures c where c.user_id=d.user_id);
 if not found then raise exception 'invalid_notification_device' using errcode='42501';end if;
 if device.last_seen_at<now()-interval '1 day' then
  update public.ddok_push_devices set last_seen_at=now() where installation=device.installation and user_id=device.user_id;
 end if;
 delete from public.ddok_push_jobs j where j.installation=device.installation and j.user_id=device.user_id
  and (j.created_at<now()-interval '1 day' or j.id::text=any(p_ack));
 if p_ack is not null then return jsonb_build_object('notifications','[]'::jsonb);end if;
 select coalesce(jsonb_agg(to_jsonb(p) order by p.sort_id),'[]') into result from (
  select j.id::text as id,j.id as sort_id,j.user_id,j.kind,
   -- 알림을 누르면 열 대상이에요. 글 알림은 글, 코멘트와 함께 읽기 알림은 그 기록이에요.
   case j.kind when 'post_comment' then (select x.post_id::text from public.ddok_comments x where x.id::text=j.event_key)
    when 'post_like' then split_part(j.event_key,':',1)
    when 'reading_comment' then j.event_key when 'book_mate_request' then j.event_key end as target
  from public.ddok_push_jobs j
  where j.installation=device.installation and j.user_id=device.user_id and j.kind=any(device.kinds)
   and not public.ddok_pair_blocked(j.actor_id,j.user_id)
   and case when j.kind='reading_comment' then exists(
    select 1 from public.ddok_reading_comments c where c.id=j.event_key::uuid
     and c.recipient_id=j.user_id and c.author_id=j.actor_id
     and public.ddok_are_book_mates(c.book_id,j.user_id,j.actor_id)
   ) else true end
   and not exists(select 1 from public.ddok_account_closures c where c.user_id=j.actor_id)
  order by j.id limit 40
 ) p;
 return jsonb_build_object('notifications',result);
end $$;

revoke all on function public.ddok_push_device(uuid,text,text[]),public.ddok_enqueue_push(),public.ddok_device_notifications(uuid,text,text[])
 from public,anon,authenticated;
revoke all on function public.ddok_friend_notifications(text,uuid) from public,anon,authenticated;
grant execute on function public.ddok_push_device(uuid,text,text[]) to authenticated;
grant execute on function public.ddok_device_notifications(uuid,text,text[]) to anon,authenticated;
grant execute on function public.ddok_friend_notifications(text,uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
