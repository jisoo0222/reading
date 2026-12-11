-- sync.sql과 community.sql 설치 후 적용해요. 개인별 기록은 함수 안에서만 사용해요.
begin;

create index if not exists ddok_states_reading_day
on public.ddok_states ((state #>> '{reading,RDY,d}'));

create or replace function public.ddok_reading_ranks()
returns jsonb language sql stable security definer set search_path='' as $$
 with today as (
  select to_char(statement_timestamp() at time zone 'Asia/Seoul','YYYY.MM.DD') as day
 ), marks as (
  select distinct s.user_id,b.id as book_id
  from today
  join public.ddok_states s on s.state #>> '{reading,RDY,d}'=today.day
  join public.member_settings m on m.id=s.user_id and m.onboarded
  join public.ddok_eligibility e on e.user_id=s.user_id
  cross join lateral jsonb_each(case when jsonb_typeof(s.state #> '{reading,RDY,p}')='object'
   then s.state #> '{reading,RDY,p}' else '{}'::jsonb end) mark
  join public.ddok_books b on b.id=substring(mark.key from '^[0-9]{1,6}(?=-)')::int
   and substring(mark.key from '-([0-9]{1,6})$')::int between 1 and b.pages
  where mark.key ~ '^[0-9]{1,6}-[0-9]{1,6}$' and mark.value='1'::jsonb
   and not exists(select 1 from public.ddok_account_closures c where c.user_id=s.user_id)
 ), counts as (
  select book_id,count(*)::int as readers from marks group by book_id
 )
 select jsonb_build_object('day',today.day,'books',coalesce((
  select jsonb_agg(to_jsonb(c) order by c.readers desc,c.book_id) from counts c
 ),'[]'::jsonb)) from today
$$;

revoke all on function public.ddok_reading_ranks() from public,anon,authenticated;
grant execute on function public.ddok_reading_ranks() to anon,authenticated;

commit;
