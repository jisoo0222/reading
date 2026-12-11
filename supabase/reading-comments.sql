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
 created_at timestamptz not null default now(),
 seen_at timestamptz,
 unique(author_id,recipient_id,book_id,page_no,paragraph_no,segment_no),
 check(author_id<>recipient_id)
);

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

create or replace function public.ddok_reading_exchange(p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); peer uuid; target_id uuid; b integer; p integer; para integer; seg integer; content text; result jsonb;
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

 if p_action='send' then
  peer=(p_data->>'peer')::uuid;b=(p_data->>'book')::integer;
  p=(p_data->>'page')::integer;para=(p_data->>'paragraph')::integer;seg=(p_data->>'segment')::integer;
  content=btrim(p_data->>'body');
  if content is null or char_length(content) not between 1 and 2000
   or para is null or para not between 0 and 999 or seg is null or seg not between 0 and 999
   or not exists(select 1 from public.ddok_books where id=b and p between 1 and pages) then
   raise exception 'invalid_reading_comment' using errcode='22023';
  end if;
  if peer is null then raise exception 'reading_friend_required' using errcode='42501';end if;
  perform public.ddok_social_lock_pair(u,peer);
  if not public.ddok_can_share_reading_comment(u,peer) then
   raise exception 'reading_friend_required' using errcode='42501';
  end if;
  insert into public.ddok_reading_comments(author_id,recipient_id,book_id,page_no,paragraph_no,segment_no,body,spoiler)
   values(u,peer,b,p,para,seg,content,coalesce((p_data->>'spoiler')::boolean,false))
   on conflict(author_id,recipient_id,book_id,page_no,paragraph_no,segment_no)
   do update set body=excluded.body,spoiler=excluded.spoiler
   returning id into target_id;
  if target_id is null then raise exception 'invalid_reading_comment' using errcode='22023';end if;
  return jsonb_build_object('id',target_id);
 end if;

 if p_action='seen' then
  update public.ddok_reading_comments c set seen_at=coalesce(c.seen_at,now())
  where c.id=(p_data->>'id')::uuid and c.recipient_id=u
   and public.ddok_can_share_reading_comment(u,c.author_id);
  return jsonb_build_object('ok',found);
 end if;

 if p_action='seen_all' then
  update public.ddok_reading_comments c set seen_at=now()
  where c.recipient_id=u and c.seen_at is null and public.ddok_can_share_reading_comment(u,c.author_id);
  return jsonb_build_object('ok',true);
 end if;

 if p_action='inbox' or p_action='book' then
  b=(p_data->>'book')::integer;
  with visible as (
   select c.id,c.book_id,book.title as book_title,c.page_no,c.paragraph_no,c.segment_no,c.body,c.spoiler,c.created_at,c.seen_at,
    c.author_id=u as mine,peer.id as peer_id,peer.nickname as peer_name
   from public.ddok_reading_comments c
   join public.ddok_books book on book.id=c.book_id
   join public.profiles peer on peer.id=case when c.author_id=u then c.recipient_id else c.author_id end
   where ((p_action='inbox' and c.recipient_id=u) or
    (p_action='book' and c.book_id=b and (c.author_id=u or c.recipient_id=u)))
    and public.ddok_can_share_reading_comment(u,peer.id)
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
