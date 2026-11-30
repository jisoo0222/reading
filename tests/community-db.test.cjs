// 테스트 전용 PostgreSQL(WASM). 앱에 포함되지 않아요.
// node tests/community-db.test.cjs <@electric-sql/pglite 설치 경로>
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {PGlite}=require(process.argv[2]||'@electric-sql/pglite');
async function main(){
 const db=new PGlite();let checks=0;
 await db.exec(`create role anon;create role authenticated;create role service_role bypassrls;
 create schema auth;create table auth.users(id uuid primary key);
 create function auth.uid() returns uuid language sql as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
 grant usage on schema auth to anon,authenticated,service_role;grant execute on function auth.uid() to anon,authenticated,service_role;
 create table public.profiles(id uuid primary key,nickname text,avatar_url text,reading_type text,discoverable boolean);
 create table public.member_settings(id uuid primary key,age integer,daily_goal integer,reading_answers jsonb,onboarded boolean);
 create function public.ddokdok_create_member() returns trigger language plpgsql as $$begin
  insert into public.profiles(id) values(new.id);
  insert into public.member_settings(id) values(new.id);
  return new;
 end $$;
 create trigger ddokdok_auth_user_created after insert on auth.users for each row execute function public.ddokdok_create_member();`);
 const root=path.join(__dirname,'..');
 await db.exec(fs.readFileSync(path.join(root,'supabase/sync.sql'),'utf8'));
 await db.exec(fs.readFileSync(path.join(root,'supabase/community.sql'),'utf8'));
 // 재실행해도 기존 데이터와 권한을 손상하지 않아요.
 await db.exec(fs.readFileSync(path.join(root,'supabase/community.sql'),'utf8'));
 const socialSql=fs.readFileSync(path.join(root,'supabase/social.sql'),'utf8');
 await db.exec(socialSql);await db.exec(socialSql);
 const users=['00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004'];
 for(const u of users)await db.query('insert into auth.users values($1)',[u]);
 const pending=(await db.query('select (select count(*) from public.profiles)::int profiles,(select count(*) from public.member_settings)::int settings')).rows[0];
 assert.deepEqual(pending,{profiles:0,settings:0});checks++;
 const [a,b,mod,minor]=users;
 async function as(u,role=u?'authenticated':null){await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[u||'']);if(role)await db.exec('set role '+role);}
 async function rpc(action,data={}){return (await db.query('select public.ddok_community($1,$2::jsonb) as data',[action,JSON.stringify(data)])).rows[0].data;}
 async function social(action,data={}){return (await db.query('select public.ddok_social($1,$2::jsonb) as data',[action,JSON.stringify(data)])).rows[0].data;}
 async function deny(fn,why){await assert.rejects(fn);checks++;}
 for(const u of [a,b,mod]){await as(u);await rpc('confirm_age',{age_band:'14plus'});await rpc('accept_terms',{version:'2026-11-24.1'});}
 await as(null,'anon');await deny(()=>rpc('create_post',{kind:'자유',body:'안녕',visibility:0}),'guest write');
 await as(minor);await deny(()=>rpc('confirm_age',{age_band:'13'}),'age');await deny(()=>rpc('create_post',{kind:'자유',body:'안녕',visibility:0}),'no eligibility');
 await deny(()=>db.query('insert into public.profiles(id,nickname) values($1,$2)',[minor,'독자']),'profile needs age confirmation');
 await as(a);await db.query('insert into public.profiles(id,nickname,discoverable) values($1,$2,true)',[a,'독자A']);
 await deny(()=>db.query('insert into public.profiles(id,nickname) values($1,$2)',[b,'위조']),'profile owner');
 const first=(await rpc('create_post',{kind:'자유',body:'첫 글',visibility:0})).id;
 const privatePost=(await rpc('create_post',{kind:'자유',body:'비공개 글',visibility:2})).id;
 const friendPost=(await rpc('create_post',{kind:'자유',body:'친구 글',visibility:1})).id;
 assert.deepEqual((await rpc('my_posts',{user_id:b})).map(p=>p.id).sort(),[first,privatePost,friendPost].sort());checks++;
 await as(b);assert.equal((await rpc('feed')).length,1);checks++;
 assert.deepEqual(await rpc('my_posts',{user_id:a}),[]);checks++;
 await as(null,'anon');await deny(()=>rpc('my_posts',{user_id:a}),'guest archive');await as(b);
 await deny(()=>rpc('detail',{id:privatePost}),'private');await deny(()=>rpc('detail',{id:friendPost}),'not friends');
 await deny(()=>rpc('delete_post',{id:first}),'other post');await deny(()=>db.query('select * from public.ddok_reports'),'reports RLS');
 const comment=(await rpc('create_comment',{post_id:first,body:'댓글'})).id;
 await as(a);await deny(()=>rpc('delete_comment',{id:comment}),'other comment');
 await as(b);await rpc('edit_comment',{id:comment,post_id:first,body:'고친 댓글'});assert.equal((await rpc('detail',{id:first})).comments[0].body,'고친 댓글');checks++;
 const report=(await rpc('report',{target_type:'post',target_id:first,reason:'harassment',detail:'신고 내용'})).id;
 assert.equal((await rpc('report',{target_type:'post',target_id:first,reason:'harassment'})).id,report);checks++;
 await deny(()=>rpc('moderation_queue'),'not moderator');await deny(()=>db.query('insert into public.ddok_moderators values($1)',[b]),'self promote');
 await rpc('block',{user_id:a});assert.equal((await rpc('feed')).length,0);checks++;
 await as(a);await deny(()=>rpc('report',{target_type:'comment',target_id:comment,reason:'other'}),'blocked comment');
 await as(b);await rpc('unblock',{user_id:a});assert.equal((await rpc('feed')).length,1);checks++;
 await as(null);await db.query('insert into public.ddok_moderators values($1)',[mod]);
 await db.query('insert into public.profiles(id,nickname,discoverable) values($1,$2,true)',[mod,'운영 계정']);
 await as(b);const againstMod=(await rpc('report',{target_type:'user',target_id:mod,reason:'other'})).id;
 await as(mod);assert.equal((await rpc('moderation_queue')).length,1);checks++;
 await deny(()=>rpc('moderate',{report_id:againstMod,action:'dismiss',note:'내 신고 무효화 시도'}),'own report moderation');
 await rpc('moderate',{report_id:report,action:'hide',note:'규칙 위반 확인'});
 await as(b);assert.equal((await rpc('feed')).length,0);checks++;
 await deny(()=>rpc('detail',{id:first}),'hidden post');
 await as(mod);await rpc('moderate',{report_id:report,action:'restore',note:'추가 확인 후 복원'});
 await rpc('moderate',{report_id:report,action:'restrict',note:'반복 위반 제한'});
 await as(a);await deny(()=>rpc('create_post',{kind:'자유',body:'제한 우회',visibility:0}),'restriction');
 await as(mod);await rpc('moderate',{report_id:report,action:'release',note:'제한 해제'});
 await as(a);await rpc('edit_post',{id:first,body:'수정 글',kind:'자유',visibility:0});assert.equal((await rpc('detail',{id:first})).post.body,'수정 글');checks++;
 await deny(()=>rpc('create_post',{kind:'밸런스',body:'선택',visibility:0}),'missing poll');
 const poll=(await rpc('create_post',{kind:'밸런스',body:'선택',visibility:0,options:['A','B']})).id;
 await rpc('vote',{post_id:poll,choice:1});assert.deepEqual((await rpc('detail',{id:poll})).post.votes,[0,1]);checks++;
 await as(null,'anon');assert.ok((await rpc('feed')).length>=1);checks++;
 await deny(()=>social('search',{query:'독자'}),'guest friend search');
 await as(null);
 await db.query('insert into public.profiles(id,nickname,discoverable) values($1,$2,true)',[b,'독자B']);
 await db.query('update public.profiles set discoverable=false where id=$1',[mod]);
 await db.query('insert into public.member_settings(id,onboarded) values($1,true),($2,true),($3,true)',[a,b,mod]);
 await db.query('update public.member_settings set daily_goal=1 where id=$1',[a]);
 await db.query('insert into public.ddok_wallets values($1,40)',[a]);
 const releaseDay=(await db.query("select to_char(now() at time zone 'Asia/Seoul','YYYY.MM.DD') as point_day")).rows[0].point_day;
 async function claim(mission,book=null){return (await db.query('select public.ddok_claim_point($1,$2,$3) as data',[mission,releaseDay,book])).rows[0].data;}
 await as(a);
 await deny(()=>claim('att'),'opening the app earns no points');
 await deny(()=>claim('talk'),'posting comments earns no points');
 await deny(()=>claim('first'),'first page requires a saved page');
 await deny(()=>claim('jeong'),'reading goal requires saved pages');
 const reading={RDY:{d:releaseDay,p:{'65-1':1}},ST:{65:{pg:1}}};
 await db.query('select public.ddok_save_state($1,0)',[{version:1,reading}]);
 assert.equal((await claim('first')).balance,60);checks++;
 assert.equal((await claim('first')).granted,0);checks++;
 assert.equal((await claim('jeong')).granted,50);checks++;
 await deny(()=>claim('streak'),'streak requires three days');
 await deny(()=>claim('done',65),'completion requires final page');
 await as(null);
 await db.query("insert into public.ddok_read_days values($1,(now() at time zone 'Asia/Seoul')::date - 1),($1,(now() at time zone 'Asia/Seoul')::date - 2)",[a]);
 await as(a);
 assert.equal((await claim('streak')).granted,60);checks++;
 reading.ST[65].pg=6;
 await db.query('select public.ddok_save_state($1,1)',[{version:1,reading}]);
 assert.equal((await claim('done',65)).balance,270);checks++;
 assert.equal((await claim('done',65)).granted,0);checks++;
 await as(minor);await deny(()=>social('list'),'unconfirmed age');
 await as(a);assert.deepEqual((await social('search',{query:'독자'})).users.map(p=>p.id),[b]);checks++;
 await deny(()=>social('request',{id:mod}),'hidden profile');
 assert.equal((await social('request',{id:b})).relation,'sent');checks++;
 await deny(()=>social('accept',{id:b}),'sender cannot approve');
 await as(b);assert.deepEqual((await social('list')).incoming.map(p=>p.id),[a]);checks++;
 assert.equal((await social('request',{id:a})).relation,'received');checks++;
 await deny(()=>rpc('detail',{id:friendPost}),'pending request is not a friend');
 assert.equal((await social('accept',{id:a})).relation,'friend');checks++;
 assert.ok((await rpc('feed')).some(p=>p.id===friendPost));checks++;
 assert.equal((await social('remove',{id:a})).removed,true);checks++;
 await deny(()=>rpc('detail',{id:friendPost}),'removed friend');
 await as(a);await social('request',{id:b});assert.equal((await social('cancel',{id:b})).removed,true);checks++;
 await social('request',{id:b});await as(b);await social('accept',{id:a});
 await rpc('block',{user_id:a});await deny(()=>social('request',{id:a}),'blocked friend');
 await rpc('unblock',{user_id:a});assert.equal((await social('list')).friends.length,0);checks++;
 await deny(()=>rpc('detail',{id:friendPost}),'unblocking does not restore a friendship');
 await as(mod);const cascadedReport=(await rpc('report',{target_type:'comment',target_id:comment,reason:'other'})).id;
 // 회원 삭제는 서비스 키만 준비할 수 있고, 완료 후에는 이전 JWT도 쓸 수 없어요.
 await deny(()=>db.query('select public.ddok_delete_prepare($1)',[a]),'delete other account');
 await as(null,'service_role');await db.query('select public.ddok_delete_prepare($1)',[a]);
 await as(a);await deny(()=>rpc('create_comment',{post_id:first,body:'삭제 중 저장'}),'deleting');
 await as(null);await db.query('delete from auth.users where id=$1',[a]);
 assert.equal((await db.query('select count(*)::int as n from public.profiles where id=$1',[a])).rows[0].n,0);checks++;
 assert.equal((await db.query('select count(*)::int as n from public.ddok_posts where author_id=$1',[a])).rows[0].n,0);checks++;
 assert.equal((await db.query('select count(*)::int as n from public.ddok_reports where subject_id=$1',[a])).rows[0].n,0);checks++;
 assert.equal((await db.query('select count(*)::int as n from public.ddok_reports where id=$1',[cascadedReport])).rows[0].n,0);checks++;
 await as(a);await deny(()=>rpc('confirm_age',{age_band:'14plus'}),'deleted JWT');
 await as(b);assert.equal((await rpc('feed')).length,0);checks++;
 await db.close();console.log(`PASS ${checks} permission, friendship, rewards, privacy, moderation and deletion checks`);
}
main().catch(e=>{console.error(e.message,e.cause||'');process.exitCode=1});
