-- sync.sql과 social.sql 설치 뒤에 실행해요.
begin;

create table if not exists public.ddok_reading_comments (
 id uuid primary key default gen_random_uuid(),
 author_id uuid not null references auth.users(id) on delete cascade,
 recipient_id uuid not null references auth.users(id) on delete cascade,
 book_id integer not null references public.ddok_books(id),
 page_no integer not null check (page_no>0),
 paragraph_no integer not null check (paragraph_no between 0 and 999),
 segment_no integer not null check (segment_no between 0 and 999),
 body text not null check (char_length(body) between 1 and 2000),
 spoiler boolean not null default false,
 selection jsonb,
 liked_at timestamptz,
 created_at timestamptz not null default now(),
 seen_at timestamptz,
 unique(author_id,recipient_id,book_id,page_no,paragraph_no,segment_no),
 check(author_id<>recipient_id)
);

alter table public.ddok_reading_comments add column if not exists selection jsonb;
alter table public.ddok_reading_comments add column if not exists liked_at timestamptz;

create index if not exists ddok_reading_comments_inbox on public.ddok_reading_comments(recipient_id,created_at desc);
create index if not exists ddok_reading_comments_author_book on public.ddok_reading_comments(author_id,book_id);
create index if not exists ddok_reading_comments_recipient_book on public.ddok_reading_comments(recipient_id,book_id);
alter table public.ddok_reading_comments enable row level security;
revoke all on table public.ddok_reading_comments from public,anon,authenticated;

create or replace function public.ddok_can_share_reading_comment(a uuid,b uuid)
returns boolean language sql stable set search_path='' as $$
 select a<>b and exists(
  select 1 from public.ddok_friendships f
  where f.accepted and ((f.requester=a and f.recipient=b) or (f.requester=b and f.recipient=a))
 ) and exists(select 1 from public.ddok_eligibility e where e.user_id=b)
 and exists(select 1 from public.member_settings m where m.id=b and m.onboarded)
 and not exists(select 1 from public.ddok_account_closures c where c.user_id=b)
 and not public.ddok_pair_blocked(a,b)
$$;
revoke all on function public.ddok_can_share_reading_comment(uuid,uuid) from public,anon,authenticated;

create table if not exists public.ddok_book_mate_requests (
 id uuid primary key default gen_random_uuid(),
 book_id integer not null references public.ddok_books(id),
 requester uuid not null references auth.users(id) on delete cascade,
 recipient uuid not null references auth.users(id) on delete cascade,
 accepted boolean not null default false,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(requester<>recipient)
);
create unique index if not exists ddok_book_mate_pair on public.ddok_book_mate_requests
 (book_id,least(requester,recipient),greatest(requester,recipient));
create index if not exists ddok_book_mate_recipient on public.ddok_book_mate_requests(recipient,updated_at desc);
create index if not exists ddok_book_mate_requester on public.ddok_book_mate_requests(requester,updated_at desc);
alter table public.ddok_book_mate_requests enable row level security;
revoke all on public.ddok_book_mate_requests from public,anon,authenticated;

create or replace function public.ddok_are_book_mates(p_book integer,a uuid,b uuid)
returns boolean language sql stable set search_path='' as $$
 select public.ddok_can_share_reading_comment(a,b) and exists(
  select 1 from public.ddok_book_mate_requests m
  where m.book_id=p_book and m.accepted
   and least(m.requester,m.recipient)=least(a,b) and greatest(m.requester,m.recipient)=greatest(a,b)
 )
$$;
revoke all on function public.ddok_are_book_mates(integer,uuid,uuid) from public,anon,authenticated;

create or replace function public.ddok_book_mates(p_action text,p_book integer default null,p_peer uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); entry public.ddok_book_mate_requests;
begin
 if u is null or not exists(select 1 from public.ddok_eligibility where user_id=u)
  or not exists(select 1 from public.member_settings where id=u and onboarded)
  or exists(select 1 from public.ddok_account_closures where user_id=u) then
  raise exception 'login_required' using errcode='42501';
 end if;
 if p_action='list' then
  return coalesce((select jsonb_agg(to_jsonb(rows) order by updated_at desc,id) from (
   select m.id,m.book_id,b.title as book_title,m.accepted,m.requester=u as outgoing,
    profile.id as peer_id,coalesce(profile.nickname,'독자') as nickname,m.updated_at
   from public.ddok_book_mate_requests m
   join public.ddok_books b on b.id=m.book_id
   join public.profiles profile on profile.id=case when m.requester=u then m.recipient else m.requester end
   where (m.requester=u or m.recipient=u)
    and (p_book=m.book_id or (p_book is null and not m.accepted and m.recipient=u))
    and public.ddok_can_share_reading_comment(u,profile.id)
   order by m.updated_at desc,m.id limit 60
  ) rows),'[]'::jsonb);
 end if;
 -- 알림 목록: 받은 초대와 최근 30일 안에 수락된 함께 읽기를 보여 줘요.
 if p_action='inbox' then
  return coalesce((select jsonb_agg(to_jsonb(rows) order by updated_at desc,id) from (
   select m.id,m.book_id,b.title as book_title,m.accepted,m.requester=u as outgoing,
    profile.id as peer_id,coalesce(profile.nickname,'독자') as nickname,m.updated_at
   from public.ddok_book_mate_requests m
   join public.ddok_books b on b.id=m.book_id
   join public.profiles profile on profile.id=case when m.requester=u then m.recipient else m.requester end
   where ((not m.accepted and m.recipient=u)
     or (m.accepted and (m.requester=u or m.recipient=u) and m.updated_at>now()-interval '30 days'))
    and public.ddok_can_share_reading_comment(u,profile.id)
   order by m.updated_at desc,m.id limit 60
  ) rows),'[]'::jsonb);
 end if;
 if p_book is null or p_peer is null or not exists(select 1 from public.ddok_books where id=p_book) then
  raise exception 'invalid_book_mate' using errcode='22023';
 end if;
 perform pg_catalog.pg_advisory_xact_lock(173051,p_book);
 perform public.ddok_social_lock_pair(u,p_peer);
 if not public.ddok_can_share_reading_comment(u,p_peer) then
  raise exception 'reading_friend_required' using errcode='42501';
 end if;
 select * into entry from public.ddok_book_mate_requests m
 where m.book_id=p_book and least(m.requester,m.recipient)=least(u,p_peer)
  and greatest(m.requester,m.recipient)=greatest(u,p_peer);
 if p_action='request' then
  if entry.id is not null then
   if not entry.accepted and entry.recipient=u then raise exception 'book_mate_accept_required' using errcode='22023';end if;
   return jsonb_build_object('ok',true);
  end if;
  if (select count(*) from public.ddok_book_mate_requests m where m.book_id=p_book
    and (m.requester=u or (m.recipient=u and m.accepted))
    and public.ddok_can_share_reading_comment(u,case when m.requester=u then m.recipient else m.requester end))>=4 then
   raise exception 'book_mate_limit' using errcode='22023';
  end if;
  -- 이미 다른 메이트와 이 책을 같이 읽는 친구는 새로 초대할 수 없어요. 혼자 읽는 중이면 괜찮아요.
  if exists(select 1 from public.ddok_book_mate_requests m where m.book_id=p_book and m.accepted
    and (m.requester=p_peer or m.recipient=p_peer) and u not in (m.requester,m.recipient)) then
   raise exception 'peer_has_book_mates' using errcode='22023';
  end if;
  insert into public.ddok_book_mate_requests(book_id,requester,recipient) values(p_book,u,p_peer);
 elsif p_action='accept' then
  if entry.id is null or entry.recipient<>u then raise exception 'book_mate_request_required' using errcode='42501';end if;
  if entry.accepted then return jsonb_build_object('ok',true);end if;
  if (select count(*) from public.ddok_book_mate_requests m where m.book_id=p_book
    and (m.requester=u or (m.recipient=u and m.accepted))
    and public.ddok_can_share_reading_comment(u,case when m.requester=u then m.recipient else m.requester end))>=4 then
   raise exception 'book_mate_limit' using errcode='22023';
  end if;
  -- 이미 다른 메이트와 이 책을 같이 읽고 있으면 다른 사람의 초대는 수락할 수 없어요.
  if exists(select 1 from public.ddok_book_mate_requests m where m.book_id=p_book and m.accepted
    and (m.requester=u or m.recipient=u) and entry.requester not in (m.requester,m.recipient)) then
   raise exception 'already_has_book_mates' using errcode='22023';
  end if;
  update public.ddok_book_mate_requests set accepted=true,updated_at=now() where id=entry.id;
 elsif p_action='cancel' and not entry.accepted and entry.requester=u
    or p_action='decline' and not entry.accepted and entry.recipient=u
    or p_action='leave' and entry.accepted then
  delete from public.ddok_book_mate_requests where id=entry.id;
 else
  raise exception 'book_mate_request_required' using errcode='42501';
 end if;
 return jsonb_build_object('ok',true);
end $$;
revoke all on function public.ddok_book_mates(text,integer,uuid) from public,anon,authenticated;
grant execute on function public.ddok_book_mates(text,integer,uuid) to authenticated;

create or replace function public.ddok_remove_book_mates()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 delete from public.ddok_book_mate_requests m
 where least(m.requester,m.recipient)=least(old.requester,old.recipient)
  and greatest(m.requester,m.recipient)=greatest(old.requester,old.recipient);
 return old;
end $$;
revoke all on function public.ddok_remove_book_mates() from public,anon,authenticated;
drop trigger if exists ddok_remove_book_mates on public.ddok_friendships;
create trigger ddok_remove_book_mates after delete on public.ddok_friendships
 for each row execute function public.ddok_remove_book_mates();

create or replace function public.ddok_reading_mate_progress(p_book integer,p_peers uuid[])
returns jsonb language sql stable security definer set search_path='' as $$
 with viewer as (
  select m.id from public.member_settings m
  join public.ddok_eligibility e on e.user_id=m.id
  where m.id=auth.uid() and m.onboarded
   and not exists(select 1 from public.ddok_account_closures c where c.user_id=m.id)
   and cardinality(p_peers) between 1 and 4
 ), mates as (
  select s.user_id as id,
   case when s.state #>> array['reading','ST',b.id::text,'pg'] ~ '^[0-9]{1,6}$'
    then (s.state #>> array['reading','ST',b.id::text,'pg'])::integer end as page,
   b.pages
  from viewer v
  join public.ddok_books b on b.id=p_book
  join public.ddok_states s on s.user_id=any(p_peers)
  where public.ddok_are_book_mates(b.id,v.id,s.user_id)
   and s.state #> '{reading,OPN}' @> jsonb_build_array(b.id)
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'page',page) order by id),'[]'::jsonb)
 from mates where page between 1 and pages
$$;
revoke all on function public.ddok_reading_mate_progress(integer,uuid[]) from public,anon,authenticated;
grant execute on function public.ddok_reading_mate_progress(integer,uuid[]) to authenticated;

create or replace function public.ddok_reading_exchange(p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); peer uuid; target_id uuid; b integer; p integer; para integer; seg integer; content text; result jsonb; sent integer;
 selection jsonb; ending jsonb; end_page integer; end_para integer; end_seg integer; start_offset integer; end_offset integer;
begin
 if u is null or exists(select 1 from public.ddok_account_closures where user_id=u) then
  raise exception 'login_required' using errcode='42501';
 end if;
 if p_action='remove' then
  delete from public.ddok_reading_comments where author_id=u
   and book_id=(p_data->>'book')::integer and page_no=(p_data->>'page')::integer
   and paragraph_no=(p_data->>'paragraph')::integer and segment_no=(p_data->>'segment')::integer;
  return jsonb_build_object('ok',true);
 end if;
 if not exists(select 1 from public.ddok_eligibility where user_id=u)
  or not exists(select 1 from public.member_settings where id=u and onboarded) then
  raise exception 'age_confirmation_required' using errcode='42501';
 end if;

 if p_action='set_like' then
  if jsonb_typeof(p_data->'liked') is distinct from 'boolean' then
   raise exception 'invalid_reading_comment' using errcode='22023';
  end if;
  update public.ddok_reading_comments c
  set liked_at=case when (p_data->>'liked')::boolean then coalesce(c.liked_at,now()) end
  where c.id=(p_data->>'id')::uuid and c.recipient_id=u
   and public.ddok_are_book_mates(c.book_id,u,c.author_id);
  return jsonb_build_object('ok',found);
 end if;

 if p_action in ('send','send_mates') then
  b=(p_data->>'book')::integer;
  p=(p_data->>'page')::integer;para=(p_data->>'paragraph')::integer;seg=(p_data->>'segment')::integer;
  content=btrim(p_data->>'body');
  if content is null or char_length(content) not between 1 and 2000
   or para is null or para not between 0 and 999 or seg is null or seg not between 0 and 999
   or not exists(select 1 from public.ddok_books where id=b and p between 1 and pages) then
   raise exception 'invalid_reading_comment' using errcode='22023';
  end if;
  selection=nullif(p_data->'selection','null'::jsonb);
  if selection is not null then
   ending=selection->'end';
   if jsonb_typeof(selection) is distinct from 'object'
    or jsonb_typeof(selection->'start') is distinct from 'number'
    or jsonb_typeof(ending) is distinct from 'array' then
    raise exception 'invalid_reading_selection' using errcode='22023';
   end if;
   if jsonb_array_length(ending)<>4 or (selection->>'start')!~'^[0-9]{1,6}$'
    or exists(select 1 from jsonb_array_elements(ending) as entries(value)
     where jsonb_typeof(value)<>'number' or (value#>>'{}')!~'^[0-9]{1,6}$') then
    raise exception 'invalid_reading_selection' using errcode='22023';
   end if;
   start_offset=(selection->>'start')::integer;end_offset=(ending->>3)::integer;
   end_page=(ending->>0)::integer;end_para=(ending->>1)::integer;end_seg=(ending->>2)::integer;
   if end_para>999 or end_seg>999 or end_offset=0
    or (end_page,end_para,end_seg,end_offset)<=(p,para,seg,start_offset)
    or not exists(select 1 from public.ddok_books where id=b and end_page between 1 and pages) then
    raise exception 'invalid_reading_selection' using errcode='22023';
   end if;
   selection=jsonb_build_object('start',start_offset,'end',jsonb_build_array(end_page,end_para,end_seg,end_offset));
  end if;
  if p_action='send_mates' then
   perform pg_catalog.pg_advisory_xact_lock(173051,b);
   insert into public.ddok_reading_comments(author_id,recipient_id,book_id,page_no,paragraph_no,segment_no,body,spoiler,selection)
   select u,recipient.id,b,p,para,seg,content,coalesce((p_data->>'spoiler')::boolean,false),selection
   from public.ddok_book_mate_requests m
   cross join lateral (select case when m.requester=u then m.recipient else m.requester end as id) recipient
   where m.book_id=b and m.accepted and (m.requester=u or m.recipient=u)
    and public.ddok_can_share_reading_comment(u,recipient.id)
   on conflict(author_id,recipient_id,book_id,page_no,paragraph_no,segment_no)
   do update set body=excluded.body,spoiler=excluded.spoiler,selection=excluded.selection;
   get diagnostics sent=row_count;
   return jsonb_build_object('sent',sent);
  end if;
  peer=(p_data->>'peer')::uuid;
  if peer is null then raise exception 'reading_mate_required' using errcode='42501';end if;
  perform pg_catalog.pg_advisory_xact_lock(173051,b);
  perform public.ddok_social_lock_pair(u,peer);
  if not public.ddok_are_book_mates(b,u,peer) then
   raise exception 'reading_mate_required' using errcode='42501';
  end if;
  insert into public.ddok_reading_comments(author_id,recipient_id,book_id,page_no,paragraph_no,segment_no,body,spoiler,selection)
   values(u,peer,b,p,para,seg,content,coalesce((p_data->>'spoiler')::boolean,false),selection)
   on conflict(author_id,recipient_id,book_id,page_no,paragraph_no,segment_no)
   do update set body=excluded.body,spoiler=excluded.spoiler,selection=excluded.selection
   returning id into target_id;
  if target_id is null then raise exception 'invalid_reading_comment' using errcode='22023';end if;
  return jsonb_build_object('id',target_id);
 end if;

 if p_action='seen' then
  update public.ddok_reading_comments c set seen_at=coalesce(c.seen_at,now())
  where c.id=(p_data->>'id')::uuid and c.recipient_id=u
   and public.ddok_are_book_mates(c.book_id,u,c.author_id);
  return jsonb_build_object('ok',found);
 end if;

 if p_action='seen_all' then
  update public.ddok_reading_comments c set seen_at=now()
  where c.recipient_id=u and c.seen_at is null and public.ddok_are_book_mates(c.book_id,u,c.author_id);
  return jsonb_build_object('ok',true);
 end if;

 if p_action='inbox' or p_action='book' then
  b=(p_data->>'book')::integer;
  with visible as (
   select c.id,c.book_id,book.title as book_title,c.page_no,c.paragraph_no,c.segment_no,c.body,c.spoiler,c.created_at,c.seen_at,c.selection,c.liked_at,
    c.author_id=u as mine,peer.id as peer_id,peer.nickname as peer_name
   from public.ddok_reading_comments c
   join public.ddok_books book on book.id=c.book_id
   join public.profiles peer on peer.id=case when c.author_id=u then c.recipient_id else c.author_id end
   where ((p_action='inbox' and c.recipient_id=u) or
    (p_action='book' and c.book_id=b and (c.author_id=u or c.recipient_id=u)))
    and case when c.author_id=u then public.ddok_can_share_reading_comment(u,peer.id)
     else public.ddok_are_book_mates(c.book_id,u,peer.id) end
   order by c.created_at desc,c.id
   limit case when p_action='inbox' then 50 else null end
  )
  select coalesce(jsonb_agg(to_jsonb(visible) order by created_at desc,id),'[]'::jsonb) into result from visible;
  return result;
 end if;
 raise exception 'invalid_reading_action' using errcode='22023';
end $$;

revoke all on function public.ddok_reading_exchange(text,jsonb) from public,anon,authenticated;
grant execute on function public.ddok_reading_exchange(text,jsonb) to authenticated;
commit;
