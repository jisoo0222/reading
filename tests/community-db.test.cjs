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
 const readingSql=fs.readFileSync(path.join(root,'supabase/reading-comments.sql'),'utf8');
 await db.exec(readingSql);await db.exec(readingSql);
 const pushSql=fs.readFileSync(path.join(root,'supabase/push.sql'),'utf8');
 await db.exec(pushSql);await db.exec(pushSql);
 const ranksSql=fs.readFileSync(path.join(root,'supabase/reading-ranks.sql'),'utf8');
 await db.exec(ranksSql);await db.exec(ranksSql);
 const users=['00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004'];
 for(const u of users)await db.query('insert into auth.users values($1)',[u]);
 const pending=(await db.query('select (select count(*) from public.profiles)::int profiles,(select count(*) from public.member_settings)::int settings')).rows[0];
 assert.deepEqual(pending,{profiles:0,settings:0});checks++;
 const [a,b,mod,minor]=users;
 async function as(u,role=u?'authenticated':null){await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[u||'']);if(role)await db.exec('set role '+role);}
 async function rpc(action,data={}){return (await db.query('select public.ddok_community($1,$2::jsonb) as data',[action,JSON.stringify(data)])).rows[0].data;}
 async function social(action,data={}){return (await db.query('select public.ddok_social($1,$2::jsonb) as data',[action,JSON.stringify(data)])).rows[0].data;}
 async function friendAlerts(action='list',id=null){return (await db.query('select public.ddok_friend_notifications($1,$2) as data',[action,id])).rows[0].data;}
 async function exchange(action,data={}){return (await db.query('select public.ddok_reading_exchange($1,$2::jsonb) as data',[action,JSON.stringify(data)])).rows[0].data;}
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
 const replyParent=(await rpc('create_comment',{post_id:first,body:'답글을 받을 댓글'})).id;
 await as(a);
 const reply=(await rpc('create_comment',{post_id:first,parent_id:replyParent,body:'답글'})).id;
 const thread=await rpc('detail',{id:first});
 assert.equal(thread.replies_supported,true);checks++;
 assert.equal(thread.comments.find(c=>c.id===reply).parent_id,replyParent);checks++;
 await assert.rejects(()=>rpc('create_comment',{post_id:friendPost,parent_id:replyParent,body:'다른 글의 댓글'}),/reply_unavailable/);checks++;
 await assert.rejects(()=>rpc('create_comment',{post_id:first,parent_id:reply,body:'두 단계 답글'}),/reply_unavailable/);checks++;
 await as(mod);await rpc('block',{user_id:b});
 const filtered=(await rpc('detail',{id:first})).comments;
 assert.equal(filtered.some(c=>c.id===replyParent),false);checks++;
 assert.equal(filtered.find(c=>c.id===reply).parent_id,null);checks++;
 await assert.rejects(()=>rpc('create_comment',{post_id:first,parent_id:replyParent,body:'차단된 댓글'}),/reply_unavailable/);checks++;
 await rpc('unblock',{user_id:b});
 await as(b);await rpc('delete_comment',{id:replyParent});
 assert.equal((await rpc('detail',{id:first})).comments.find(c=>c.id===reply).parent_id,null);checks++;
 await as(a);await rpc('delete_comment',{id:reply});await as(b);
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
 async function ranks(){return (await db.query('select public.ddok_reading_ranks() as data')).rows[0].data;}
 await as(null,'anon');assert.deepEqual(await ranks(),{day:releaseDay,books:[]});checks++;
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
 await as(b);
 await db.query('select public.ddok_save_state($1,0)',[{version:1,reading:{RDY:{d:releaseDay,p:{'65-1':1,'65-2':1,'6-1':1,'6-200000':1,'78-1':0,'invalid':1}}}}]);
 await as(mod);
 await db.query('select public.ddok_save_state($1,0)',[{version:1,reading:{RDY:{d:'2000.01.01',p:{'65-1':1}}}}]);
 await as(null,'anon');
 assert.deepEqual(await ranks(),{day:releaseDay,books:[{book_id:65,readers:2},{book_id:6,readers:1}]});checks++;
 await as(minor);await deny(()=>social('list'),'unconfirmed age');
 await deny(()=>social('recommend'),'unconfirmed age recommendation');
 await as(a);assert.deepEqual((await social('search',{query:'독자'})).users.map(p=>p.id),[b]);checks++;
 assert.deepEqual(await social('recommend'),{type:null,users:[]});checks++;
 await as(null);await db.query("update public.profiles set reading_type=case when id=$1 then 'FADJ' else 'FADI' end where id in ($1,$2,$3)",[b,a,mod]);
 await as(a);
 assert.deepEqual((await social('recommend')).users.map(p=>[p.id,p.type]),[[b,'FADJ']]);checks++;
 await as(null);await db.query('update public.profiles set discoverable=true where id=$1',[mod]);
 await as(a);assert.deepEqual((await social('recommend')).users.map(p=>p.id),[mod,b]);checks++;
 await as(null);await db.query('update public.profiles set discoverable=false where id=$1',[mod]);
 await as(a);
 await deny(()=>social('request',{id:mod}),'hidden profile');
 const [aDevice,bDevice]=['10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000002'];
 const deviceToken='a'.repeat(43);
 await db.query('select public.ddok_push_device($1,$2,$3)',[aDevice,deviceToken,['friend_accepted','book_mate_accepted']]);
 await as(b);
 await db.query('select public.ddok_push_device($1,$2,$3)',[bDevice,deviceToken,['friend_request','book_mate_request','reading_comment']]);
 await as(a);
 assert.equal((await social('request',{id:b})).relation,'sent');checks++;
 assert.deepEqual(await friendAlerts(),[]);checks++;
 assert.deepEqual((await social('recommend')).users,[]);checks++;
 await deny(()=>social('accept',{id:b}),'sender cannot approve');
 await as(b);assert.deepEqual((await social('list')).incoming.map(p=>p.id),[a]);checks++;
 assert.equal((await social('request',{id:a})).relation,'received');checks++;
 const incomingAlerts=await friendAlerts();
 assert.deepEqual(incomingAlerts.map(n=>n.kind),['friend_request']);checks++;
 await deny(()=>rpc('detail',{id:friendPost}),'pending request is not a friend');
 assert.equal((await social('accept',{id:a})).relation,'friend');checks++;
 assert.deepEqual(await friendAlerts('seen',incomingAlerts[0].id),{ok:true});
 assert.ok((await friendAlerts())[0].seen_at);checks++;
 await as(a);
 assert.deepEqual((await friendAlerts()).map(n=>[n.kind,n.seen_at]),[['friend_accepted',null]]);checks++;
 assert.deepEqual(await friendAlerts('seen',incomingAlerts[0].id),{ok:false});checks++;
 for(const [device,recipient,kind] of [[aDevice,a,'friend_accepted'],[bDevice,b,'friend_request']]){
  const {data}= (await db.query('select public.ddok_device_notifications($1,$2) as data',[device,deviceToken])).rows[0];
  assert.deepEqual(data.notifications.map(n=>[n.user_id,n.kind]),[[recipient,kind]]);checks++;
 }
 await as(b);
 assert.ok((await rpc('feed')).some(p=>p.id===friendPost));checks++;
 const anchor={book:65,page:2,paragraph:0,segment:1},note={...anchor,peer:b,body:'같은 문장을 읽고 남긴 코멘트',spoiler:true};
 async function mateProgress(book,peers){
  return (await db.query('select public.ddok_reading_mate_progress($1,$2::uuid[]) as data',[book,peers])).rows[0].data;
 }
 async function bookMates(action,book=null,peer=null){
  return (await db.query('select public.ddok_book_mates($1,$2,$3) as data',[action,book,peer])).rows[0].data;
 }
 async function deviceKinds(device){
  return (await db.query('select public.ddok_device_notifications($1,$2) as data',[device,deviceToken])).rows[0].data.notifications.map(n=>n.kind);
 }
 await as(null);
 for(const peer of [b,mod]){
  const data={OPN:[65],ST:{65:{pg:2}}};
  await db.query("update public.ddok_states set state=jsonb_set(state,'{reading}',(state->'reading')||$2::jsonb) where user_id=$1",[peer,data]);
 }
 const {id:legacyNote}=(await db.query(`insert into public.ddok_reading_comments
  (author_id,recipient_id,book_id,page_no,paragraph_no,segment_no,body)
  values($1,$2,65,2,0,2,'예전에 친구에게 보낸 코멘트') returning id`,[a,b])).rows[0];
 await as(null,'anon');await deny(()=>mateProgress(65,[b]),'guest mate progress');
 await as(a);
 await deny(()=>bookMates('request',65,mod),'only accepted friends can receive book invitations');
 assert.deepEqual(await bookMates('request',65,b),{ok:true});checks++;
 await deny(()=>bookMates('accept',65,b),'requester cannot accept own book invitation');
 await assert.rejects(()=>exchange('send',note),/reading_mate_required/);checks++;
 assert.deepEqual(await exchange('send_mates',note),{sent:0});checks++;
 assert.deepEqual(await mateProgress(65,[b]),[]);checks++;
 assert.ok((await deviceKinds(bDevice)).includes('book_mate_request'));checks++;
 assert.ok(!(await deviceKinds(bDevice)).includes('reading_comment'));checks++;
 await as(b);
 assert.deepEqual(await exchange('book',{book:65}),[]);checks++;
 assert.deepEqual(await exchange('inbox'),[]);checks++;
 assert.deepEqual(await exchange('seen',{id:legacyNote}),{ok:false});checks++;
 await as(a);await exchange('remove',{...anchor,segment:2});
 await as(b);
 assert.deepEqual((await bookMates('list')).map(row=>[row.book_id,row.peer_id,row.accepted]),[[65,a,false]]);checks++;
 assert.deepEqual(await bookMates('accept',65,a),{ok:true});checks++;
 assert.deepEqual(await bookMates('list'),[]);checks++;
 assert.ok(!(await deviceKinds(bDevice)).includes('book_mate_request'));checks++;
 assert.ok((await deviceKinds(aDevice)).includes('book_mate_accepted'));checks++;
 await as(a);
 assert.deepEqual((await bookMates('list',65)).map(row=>[row.peer_id,row.accepted]),[[b,true]]);checks++;
 assert.deepEqual(await bookMates('list',6),[]);checks++;
 assert.deepEqual(await mateProgress(65,[b,mod]),[{id:b,page:2}]);checks++;
 assert.deepEqual(await mateProgress(6,[b]),[]);checks++;
 assert.deepEqual(await mateProgress(65,[b,mod,minor,a,b]),[]);checks++;
 await as(mod);assert.deepEqual(await mateProgress(65,[b]),[]);checks++;
 await as(a);
 const automatic={...anchor,segment:4,body:'함께 읽는 책에 남긴 코멘트'};
 const selection={start:3,end:[3,0,0,7]};
 await assert.rejects(()=>exchange('send',{...note,book:6}),/reading_mate_required/);checks++;
 assert.deepEqual(await exchange('send_mates',{...automatic,book:6}),{sent:0});checks++;
 await assert.rejects(()=>exchange('send_mates',{...automatic,selection:{start:7,end:[2,0,4,5]}}),/invalid_reading_selection/);checks++;
 assert.deepEqual(await exchange('send_mates',{...automatic,selection}),{sent:1});checks++;
 await as(b);
 const [rangedComment]=await exchange('book',{book:65});
 assert.equal(rangedComment.body,automatic.body);checks++;
 assert.deepEqual(rangedComment.selection,selection);checks++;
 assert.deepEqual(await exchange('set_like',{id:rangedComment.id,liked:true}),{ok:true});checks++;
 assert.ok((await exchange('book',{book:65}))[0].liked_at);checks++;
 await as(a);assert.deepEqual(await exchange('set_like',{id:rangedComment.id,liked:false}),{ok:false});checks++;
 await as(mod);assert.deepEqual(await exchange('set_like',{id:rangedComment.id,liked:false}),{ok:false});checks++;
 await as(b);
 assert.deepEqual(await exchange('set_like',{id:rangedComment.id,liked:false}),{ok:true});checks++;
 assert.equal((await exchange('book',{book:65}))[0].liked_at,null);checks++;
 assert.deepEqual((await exchange('inbox')).map(row=>row.body),[automatic.body]);checks++;
 assert.ok((await deviceKinds(bDevice)).includes('reading_comment'));checks++;
 await as(a);await exchange('remove',automatic);
 const extraMates=[5,6,7,8,9].map(n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0'));
 const fourMates=extraMates.slice(0,4),fifthMate=extraMates[4];
 await as(null);
 for(const peer of extraMates){
  await db.query('insert into auth.users values($1)',[peer]);
  await db.query('insert into public.ddok_eligibility(user_id,version) values($1,$2)',[peer,'2026-11-24.1']);
  await db.query('insert into public.profiles(id,nickname,discoverable) values($1,$2,true)',[peer,'메이트']);
  await db.query('insert into public.member_settings(id,onboarded) values($1,true)',[peer]);
  await db.query('insert into public.ddok_friendships(requester,recipient,accepted) values($1,$2,true)',[a,peer]);
 }
 const mateReading={OPN:[6],ST:{6:{pg:2}}};
 for(const peer of fourMates){
  await db.query('insert into public.ddok_states(user_id,state) values($1,$2::jsonb)',[peer,{reading:mateReading}]);
 }
 for(const peer of fourMates){
  await as(a);assert.deepEqual(await bookMates('request',6,peer),{ok:true});checks++;
  await as(peer);assert.deepEqual(await bookMates('accept',6,a),{ok:true});checks++;
 }
 await as(a);
 assert.deepEqual(await mateProgress(6,fourMates),fourMates.map(id=>({id,page:2})));checks++;
 await assert.rejects(()=>bookMates('request',6,fifthMate),/book_mate_limit/);checks++;
 // 이미 다른 메이트와 이 책을 읽는 사람은 초대할 수도, 초대를 수락할 수도 없어요.
 await as(fifthMate);await assert.rejects(()=>bookMates('request',6,a),/peer_has_book_mates/);checks++;
 await as(null);
 await db.query('insert into public.ddok_friendships(requester,recipient,accepted) values($1,$2,true)',[fifthMate,fourMates[0]]);
 await db.query('insert into public.ddok_book_mate_requests(book_id,requester,recipient) values(6,$1,$2),(6,$1,$3)',[fifthMate,a,fourMates[0]]);
 await as(a);await assert.rejects(()=>bookMates('accept',6,fifthMate),/book_mate_limit/);checks++;
 await as(fourMates[0]);await assert.rejects(()=>bookMates('accept',6,fifthMate),/already_has_book_mates/);checks++;
 await as(a);
 const fourMateNote={...automatic,book:6};
 assert.deepEqual(await exchange('send_mates',fourMateNote),{sent:4});checks++;
 await exchange('remove',fourMateNote);
 await as(null);await db.query('delete from auth.users where id=any($1::uuid[])',[extraMates]);
 await as(null,'anon');await deny(()=>exchange('inbox'),'guest reading inbox');
 await as(a);await deny(()=>exchange('send',{...note,peer:mod}),'only accepted book mates');
 await deny(()=>exchange('send',{...note,page:999999}),'invalid book page');
 const shared=(await exchange('send',note)).id;
 assert.equal((await exchange('send',note)).id,shared);checks++;
 assert.equal((await exchange('book',{book:65}))[0].mine,true);checks++;
 assert.deepEqual(await exchange('inbox'),[]);checks++;
 await as(b);
 const [received]=await exchange('book',{book:65});
 assert.deepEqual([received.id,received.page_no,received.paragraph_no,received.segment_no,received.body,received.spoiler],[shared,2,0,1,note.body,true]);checks++;
 assert.equal(received.selection,null);checks++;
 assert.equal((await exchange('inbox'))[0].seen_at,null);checks++;
 await exchange('remove',anchor);
 assert.equal((await exchange('book',{book:65}))[0].id,shared);checks++;
 await as(mod);assert.deepEqual(await exchange('book',{book:65}),[]);checks++;
 assert.deepEqual(await exchange('inbox'),[]);checks++;
 assert.equal((await exchange('seen',{id:shared})).ok,false);checks++;
 await deny(()=>db.query('select * from public.ddok_reading_comments'),'no direct reading comment access');
 await as(b);assert.equal((await exchange('seen',{id:shared})).ok,true);checks++;
 assert.ok((await exchange('inbox'))[0].seen_at);checks++;
 await as(a);await exchange('remove',anchor);
 await as(b);assert.deepEqual(await exchange('inbox'),[]);checks++;
 await as(a);const {id:formerMateNote}=await exchange('send',note);await as(b);await exchange('seen_all');
 assert.ok((await exchange('inbox'))[0].seen_at);checks++;
 await bookMates('leave',65,a);
 assert.ok((await social('list')).friends.some(peer=>peer.id===a));checks++;
 assert.deepEqual(await exchange('book',{book:65}),[]);checks++;
 assert.deepEqual(await exchange('inbox'),[]);checks++;
 assert.deepEqual(await exchange('seen',{id:formerMateNote}),{ok:false});checks++;
 assert.deepEqual(await exchange('set_like',{id:formerMateNote,liked:true}),{ok:false});checks++;
 assert.ok(!(await deviceKinds(bDevice)).includes('reading_comment'));checks++;
 assert.equal((await social('remove',{id:a})).removed,true);checks++;
 await as(a);assert.deepEqual(await mateProgress(65,[b]),[]);checks++;
 await as(b);
 await deny(()=>rpc('detail',{id:friendPost}),'removed friend');
 await as(a);await social('request',{id:b});assert.equal((await social('cancel',{id:b})).removed,true);checks++;
 await social('request',{id:b});await as(b);await social('accept',{id:a});
 await rpc('block',{user_id:a});await deny(()=>social('request',{id:a}),'blocked friend');
 assert.deepEqual(await friendAlerts(),[]);checks++;
 assert.deepEqual((await social('recommend')).users,[]);checks++;
 assert.deepEqual(await exchange('inbox'),[]);checks++;
 assert.deepEqual(await exchange('book',{book:65}),[]);checks++;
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
