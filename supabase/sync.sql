-- Supabase SQL Editor에서 파일 전체를 실행해요.
-- 기존 profiles / member_settings 설치 뒤에 실행하며 재실행해도 기록은 지우지 않아요.
begin;

create table if not exists public.ddok_states (
 user_id uuid primary key references auth.users(id) on delete cascade,
 revision bigint not null default 0,
 state jsonb not null default '{"version":1}',
 updated_at timestamptz not null default now(),
 check (revision >= 0 and jsonb_typeof(state) = 'object' and octet_length(state::text) <= 5242880)
);
create table if not exists public.ddok_wallets (
 user_id uuid primary key references auth.users(id) on delete cascade,
 balance integer not null default 0 check (balance >= 0)
);
create table if not exists public.ddok_point_events (
 user_id uuid not null references auth.users(id) on delete cascade,
 event_key text not null,
 amount integer not null check (amount between -100000 and 300),
 label text not null,
 day date not null,
 mission text,
 book_id integer,
 created_at timestamptz not null default now(),
 primary key(user_id, event_key)
);
create table if not exists public.ddok_catalog (
 id text primary key,
 name text not null,
 price integer not null check (price between 0 and 100000)
);
create table if not exists public.ddok_owned_items (
 user_id uuid not null references auth.users(id) on delete cascade,
 item_id text not null references public.ddok_catalog(id),
 purchased_at timestamptz not null default now(),
 primary key(user_id, item_id)
);
create table if not exists public.ddok_read_days (
 user_id uuid not null references auth.users(id) on delete cascade,
 day date not null,
 primary key(user_id, day)
);
create table if not exists public.ddok_books (
 id integer primary key, title text not null, pages integer not null check(pages > 0)
);
-- 앱의 현재 본문 페이지 수예요. 새 본문을 넣으면 이 목록도 갱신해요.
insert into public.ddok_books(id,title,pages) values
 (4,'백치 아다다',61),(5,'동백꽃',36),(6,'날개',101),(7,'홍경래전',318),
 (8,'죄와 벌',187),(9,'메밀꽃 필 무렵',40),(10,'운수 좋은 날',52),
 (65,'새벽 세 시의 사서',6),(66,'고양이가 접어 둔 페이지',6),
 (67,'맹자 · 양혜왕 상',35),(68,'맹자 · 양혜왕 하',48),(69,'지봉유설',2627),
 (70,'마지막 정류장',5),(71,'분실물 보관소',5),(72,'오늘의 기억을 대여하시겠습니까',6),
 (73,'죽여드립니다',7),(74,'우산을 빌려드립니다',5),(75,'13번째 방',5),(76,'벽장 안의 사람',5),
 (77,'목요일의 빈 의자',6),
 (78,'화성행 반품 택배',6),
 (79,'어제의 날씨를 팝니다',6),
 (80,'302호의 연습곡',6),
 (81,'사라진 우승 트로피',6),
 (82,'파도가 멈춘 지도',6),
 (83,'퇴근길의 작은 탐사선',6),
 (84,'한 장 남은 필름',6),
 (0,'별 헤는 밤',7),
 (85,'그 여자',63),
 (86,'동정',56),
 (87,'마약',60),
 (88,'모자',65),
 (89,'번뇌',103),
 (90,'부자',104),
 (91,'산남',95),
 (92,'소금',318),
 (93,'어둠',118),
 (94,'어머니와 딸',735),
 (95,'원고료 이백원',58),
 (96,'월사금',13),
 (97,'유무',57),
 (98,'인간문제',1905),
 (99,'지하촌',272),
 (100,'채전',49),
 (101,'축구전',45),
 (102,'파금',82),
 (103,'해고',53),
 (104,'K박사의 연구',118),
 (105,'X씨',15),
 (106,'가두(街頭)',77),
 (107,'가신 어머니',104),
 (108,'감자',53),
 (109,'거지',44),
 (110,'거칠은 터',201),
 (111,'견훤(甄萱)',1494),
 (112,'결혼식',100),
 (113,'광염 소나타',146),
 (114,'광화사',125),
 (115,'구두',35),
 (116,'김덕수',98),
 (117,'김연실전',533),
 (118,'남경조약',80),
 (119,'눈보라',130),
 (120,'눈을 겨우 뜰 때',2),
 (121,'대동강은 속삭인다',112),
 (122,'대탕지 아주머니',125),
 (123,'동인 스케치',190),
 (124,'딸의 업을 이으려',95),
 (125,'마음이 옅은 자여',652),
 (126,'명문',83),
 (127,'명화 리듸아',25),
 (128,'목숨',151),
 (129,'몽상록',203),
 (130,'무능자의 안해',135),
 (131,'박첨지의 죽음',35),
 (132,'반역자',70),
 (133,'발가락이 닮았다',82),
 (134,'배따라기',102),
 (135,'배회',210),
 (136,'벗기운 대금업자',60),
 (137,'사기사',39),
 (138,'사진과 편지',60),
 (139,'석방',66),
 (140,'송동이',151),
 (141,'송첨지',76),
 (142,'시골 황서방',35),
 (143,'신앙으로',179),
 (144,'아라사 버들',48),
 (145,'아편전쟁',276),
 (146,'약한 자의 슬픔',395),
 (147,'어머니',143),
 (148,'어즈러움',50),
 (149,'왕부(王府)의 낙조(落照)',377),
 (150,'유서',355),
 (151,'을지문덕',1132),
 (152,'음악 공부',18),
 (153,'이 잔을',70),
 (154,'적막한 저녁',121),
 (155,'전제자',108),
 (156,'젊은 그들',2203),
 (157,'젊은 용사들',299),
 (158,'정희',140),
 (159,'죄와 벌',79),
 (160,'증거',44),
 (161,'찬물돌의 위엄',13),
 (162,'최선생',85),
 (163,'큰 수수께끼',106),
 (164,'태평행',381),
 (165,'태형',115),
 (166,'피고',30),
 (167,'화환',71),
 (168,'의심의 소녀',39),
 (169,'가을',60),
 (170,'금',44),
 (171,'금 따는 콩밭',82),
 (172,'노다지',77),
 (173,'두꺼비',73),
 (174,'두포전',208),
 (175,'따라지',153),
 (176,'땡볕',51),
 (177,'떡',79),
 (178,'만무방',172),
 (179,'봄과 따라지',39),
 (180,'봄봄',88),
 (181,'산골',93),
 (182,'산골 나그네',82),
 (183,'생의 반려',231),
 (184,'세발자전거',9),
 (185,'소낙비',91),
 (186,'솥',126),
 (187,'슬픈 이야기',64),
 (188,'심청',25),
 (189,'아내',78),
 (190,'애기',146),
 (191,'야앵',96),
 (192,'연기',25),
 (193,'옥토끼',29),
 (194,'이런 음악회',31),
 (195,'정분',61),
 (196,'정조',69),
 (197,'총각과 맹꽁이',57),
 (198,'형',87),
 (199,'J 의사의 고백',116),
 (200,'계집 하인',70),
 (201,'꿈',115),
 (202,'당착',21),
 (203,'물레방아',108),
 (204,'별을 안거든 우지나 말걸',157),
 (205,'뽕',124),
 (206,'속 모르는 만년필 장사',6),
 (207,'십칠원 오십전',143),
 (208,'어머니',1732),
 (209,'여이발사',49),
 (210,'옛날 꿈은 창백하더이다',111),
 (211,'은화 백동화',35),
 (212,'자기를 찾기 전',156),
 (213,'전차 차장의 일기 몇 절',73),
 (214,'젊은이의 시절',161),
 (215,'지형근',291),
 (216,'청춘',662),
 (217,'춘성',107),
 (218,'출학',39),
 (219,'피묻은 편지 몇 쪽',152),
 (220,'행랑자식',112),
 (221,'화염에 싸인 원한',240),
 (222,'환희',2012),
 (223,'경희',201),
 (224,'규원',85),
 (225,'회생한 손녀에게',30),
 (226,'4월 그믐날 밤',17),
 (227,'금도끼',7),
 (228,'꼬부랑할머니',3),
 (229,'나비의 꿈',28),
 (230,'노래 주머니',20),
 (231,'시골쥐 서울 구경',33),
 (232,'이상한 샘물',26),
 (233,'호랑이 형님',13),
 (234,'H군(君)을 생각하고',137),
 (235,'가실',134),
 (236,'길놀이',46),
 (237,'김씨부인전',34),
 (238,'난제오',109),
 (239,'도산 안창호',1379),
 (240,'드문 사람들',32),
 (241,'모르는 여인',42),
 (242,'무명',339),
 (243,'무명씨전',131),
 (244,'무정',57),
 (245,'방황',83),
 (246,'사랑에 주렸던 이들',123),
 (247,'선도자',1442),
 (248,'세조대왕',1015),
 (249,'소년의 비애',94),
 (250,'어떤 아침',35),
 (251,'어린 벗에게',414),
 (252,'옥수수',42),
 (253,'원효대사',2819),
 (254,'육장기',3),
 (255,'윤광호',112),
 (256,'이순신',2262),
 (257,'이차돈의 사',3),
 (258,'재생',2876),
 (259,'할멈',41),
 (260,'허생전',4),
 (261,'12월 12일',750),
 (262,'공포의 기록',80),
 (263,'김유정론',40),
 (264,'단발',52),
 (265,'동해',144),
 (266,'봉별기',43),
 (267,'실화',75),
 (268,'종생기',137),
 (269,'지도의 암실',76),
 (270,'지주회시',106),
 (271,'지팽이 역사',57),
 (272,'환시기',49),
 (273,'귀의 성',1165),
 (274,'빈선랑의 일미인',12),
 (275,'가로의 요술사',14),
 (276,'가을과 산양',52),
 (277,'계절',123),
 (278,'고사리',84),
 (279,'공상구락부',107),
 (280,'기우',137),
 (281,'깨뜨려지는 홍등',119),
 (282,'낙엽기',51),
 (283,'노령근해',56),
 (284,'뎃상',15),
 (285,'도시와 유령',101),
 (286,'독백',27),
 (287,'돈',39),
 (288,'들',107),
 (289,'라오코왼의 후예',62),
 (290,'마음의 의장',73),
 (291,'마작철학',189),
 (292,'막',108),
 (293,'만보',43),
 (294,'부록',82),
 (295,'북국사신',93),
 (296,'북국점경',66),
 (297,'분녀',173),
 (298,'사냥',16),
 (299,'산',42),
 (300,'산정',41),
 (301,'산협',197),
 (302,'삽화',72),
 (303,'상륙',23),
 (304,'서한',59),
 (305,'석류',60),
 (306,'성수부',37),
 (307,'성찬',75),
 (308,'성화',256),
 (309,'소라',90),
 (310,'소복과 청자',90),
 (311,'수난',40),
 (312,'수탉',32),
 (313,'시월에 피는 능금꽃',21),
 (314,'약령기',148),
 (315,'여수',312),
 (316,'오리온과 능금',58),
 (317,'오후의 해조',182),
 (318,'인간산문',133),
 (319,'일기',85),
 (320,'일요일',71),
 (321,'일표의 공능',83),
 (322,'장미 병들다',137),
 (323,'주리면... - 어떤 생활의 단편',47),
 (324,'주리야',379),
 (325,'천사와 산문시',50),
 (326,'추억',68),
 (327,'출범시대',213),
 (328,'풀닢',217),
 (329,'프레류드',160),
 (330,'합이빈(하얼빈)',76),
 (331,'해바라기',105),
 (332,'행진곡',108),
 (333,'향수',79),
 (334,'화륜',56),
 (335,'화분',1310),
 (336,'황제',139),
 (337,'낙조',347),
 (338,'냉동어',692),
 (339,'논이야기',145),
 (340,'미스터 방',94),
 (341,'민족의 죄인',321),
 (342,'반점',61),
 (343,'사호일단',237),
 (344,'쑥국새',71),
 (345,'아름다운 새벽',909),
 (346,'여인전기',1017),
 (347,'종로의 주민',134),
 (348,'집',376),
 (349,'치숙',119),
 (350,'허생전',456),
 (351,'회(懷)',193),
 (352,'갈등',222),
 (353,'고국',36),
 (354,'그믐밤',219),
 (355,'기아',87),
 (356,'기아와 살륙',88),
 (357,'만두',22),
 (358,'매월',82),
 (359,'먼동이 틀 때',232),
 (360,'무명초',174),
 (361,'미치광이',67),
 (362,'박돌의 죽음',95),
 (363,'백금',105),
 (364,'십삼원',32),
 (365,'전아사',152),
 (366,'큰물 진 뒤',101),
 (367,'탈출기',70),
 (368,'해돋이',260),
 (369,'향수',34),
 (370,'홍염',126),
 (371,'B사감과 러브레터',45),
 (372,'고향',41),
 (373,'그립은 흘긴 눈',66),
 (374,'까막잡기',88),
 (375,'동정',18),
 (376,'발',63),
 (377,'불',50),
 (378,'빈처',112),
 (379,'사립 정신병원장',66),
 (380,'새빨간 웃음',50),
 (381,'서투른 도적',35),
 (382,'술 권하는 사회',87),
 (383,'신문지와 철장',87),
 (384,'연애의 청산',35),
 (385,'우편국에서',23),
 (386,'유린',34),
 (387,'적도',1800),
 (388,'정조와 약가',96),
 (389,'타락자',401),
 (390,'피아노',22),
 (391,'할머니의 죽음',79),
 (392,'희생화',164),
 (393,'간도',9),
 (394,'간도의 봄',14),
 (395,'고향의 창공',19),
 (396,'기억에 남은 몽금포',12),
 (397,'꽃송이같은 첫 눈',5),
 (398,'나의 유년 시절',16),
 (399,'내가 좋아하는 솔',17),
 (400,'봄을 맞는 우리 집 창문',17),
 (401,'불타산 C군에게 - 그리운 고향',12),
 (402,'약수',14),
 (403,'양주동 군의 신춘평론 - 반박을 위한 반박',16),
 (404,'염상섭 씨의 논설 「명일의 길」을 읽고',30),
 (405,'원고 첫 낭독',3),
 (406,'자서소전',8),
 (407,'장혁주 선생에게',28),
 (408,'조선여성들의 밟을 길',15),
 (409,'커다란 문제 하나',6),
 (410,'표모의 마음',15),
 (411,'감격과 긴장',8),
 (412,'결전하 문단인의 결의 - 총동원 태세로',14),
 (413,'근대소설의 승리',65),
 (414,'망국인기(亡國人記)',20),
 (415,'문단 30년의 자취',861),
 (416,'반도민중의 황민화',54),
 (417,'선인장꽃',11),
 (418,'속 망국인기',93),
 (419,'여인 (추억의 더듬길)',715),
 (420,'이십세의 야망가',4),
 (421,'일장기의 물결',12),
 (422,'학병수첩',68),
 (423,'진달래꽃 선집',369),
 (424,'강원도 여성',21),
 (425,'길-아무도 모를 내 비밀',8),
 (426,'네가 봄이런가',14),
 (427,'밤이 조금만 짧았다면',24),
 (428,'병상영춘기',56),
 (429,'어떠한 부인을 맞이할까',4),
 (430,'잎이 푸르러 가시던 님이',15),
 (431,'전차가 희극을 낳아',38),
 (432,'조선의 집시-들병이 철학',56),
 (433,'행복을 등진 정열',10),
 (434,'그믐달',7),
 (435,'내가 믿는 문구 몇 개',17),
 (436,'단상 두 개',6),
 (437,'문단으로 본 경성',7),
 (438,'별호',14),
 (439,'병상예어',36),
 (440,'쓴다는 것이 죄악 같다',10),
 (441,'유행',17),
 (442,'지난 일년의 알쏭달쏭 수놓은 돗자리',33),
 (443,'하고 싶은 말 두엇',37),
 (444,'환희 - 처녀작 발표 당시의 감상',7),
 (445,'구미 부인의 가정생활',30),
 (446,'어머니와 딸',80),
 (447,'여인독거기',11),
 (448,'프랑스 가정은 얼마나 다를까',39),
 (449,'공원정조',97),
 (450,'나의 어릴 때 이야기',53),
 (451,'뭉게구름의 비밀',11),
 (452,'사라지지 않는 기억',9),
 (453,'없는 이의 행복',7),
 (454,'옛날 학교 이야기',103),
 (455,'하늘과 바람과 별과 시 · 초판 시편',52),
 (456,'돌베개',7),
 (457,'모(母),매(妹),처(妻)에게',43),
 (458,'병창어',345),
 (459,'봉아의 추억',130),
 (460,'뻐꾸기와 그애',30),
 (461,'사랑',23),
 (462,'상해 이일 저일',34),
 (463,'서백리아(西伯利亞)의 이갑(李甲)',51),
 (464,'서울 열흘',60),
 (465,'성전 삼 주년',16),
 (466,'성조기',101),
 (467,'손가락',17),
 (468,'어린 영혼(靈魂)',53),
 (469,'여름의 유모어',72),
 (470,'연분',40),
 (471,'영당할머니',50),
 (472,'잊음의 나라로',40),
 (473,'죄',52),
 (474,'죽은 새',38),
 (475,'19세기식',12),
 (476,'EPIGRAM',10),
 (477,'가을의 탐승처',2),
 (478,'권태',83),
 (479,'동경',25),
 (480,'문학과 정치',13),
 (481,'병상 이후',30),
 (482,'산책의 가을',13),
 (483,'산촌여정',64),
 (484,'슬픈 이야기',58),
 (485,'시와 소설 편집후기',5),
 (486,'실낙원',30),
 (487,'아름다운 조선말',4),
 (488,'여상 사제',3),
 (489,'최저낙원',16),
 (490,'추등잡필',79),
 (491,'혈서삼태',51),
 (492,'출가자의 유서',23),
 (493,'계절의 오행',74),
 (494,'모멸의 서',31),
 (495,'무희의 봄을 찾아서',40),
 (496,'문외한의 수첩',41),
 (497,'산사기',26),
 (498,'연륜',23),
 (499,'연인기',26),
 (500,'은하수',26),
 (501,'전조기',14),
 (502,'조선 문화는 세계 문화의 일륜',7),
 (503,'질투의 반군성',16),
 (504,'창공에 그리는 마음',11),
 (505,'청량몽',14),
 (506,'현주·냉광',8),
 (507,'횡액',16),
 (508,'「깨뜨려지는 홍등」의 평을 읽고',15),
 (509,'강의 유혹',12),
 (510,'나는 말 못했다',14),
 (511,'내가 꾸미는 여인',10),
 (512,'노인의 죽엄',14),
 (513,'달의 파란 우숨',13),
 (514,'동해의 여인',13),
 (515,'마음에 남는 풍경',14),
 (516,'마음에 남은 풍경',14),
 (517,'스크린의 여왕에게 보내는 편지',49),
 (518,'여인(旅人)',11),
 (519,'이등변삼각형의 경우',41),
 (520,'이성 간의 우정',17),
 (521,'기생집 문 앞에서 맴돌이하던 이야기',17),
 (522,'담요',31),
 (523,'6호 잡기',3),
 (524,'고도 순례 ― 경주',4),
 (525,'설 때의 유쾌와 낳을 때의 고통',14),
 (526,'이러쿵 저러쿵',39),
 (527,'장주와 프랑스',12),
 (528,'3·1 독립선언서',5),
 (529,'부에 이르는 길 (영어 원문)',13),
 (530,'촛불의 과학 · 첫 번째 강의 (영어 원문)',27),
 (531,'훈민정음 해례본',6),
 (532,'이기적인 거인',5),
 (533,'20년 후',3),
 (534,'희망은 깃털 달린 것 외 두 편',3),
 (535,'명상록 · 아침에 떠올릴 것',2),
 (536,'게티즈버그 연설',2),
 (537,'공부에 대하여',3),
 (538,'촛불의 과학 · 심지는 어떻게 타는가',2),
 (539,'문장은 어떻게 말을 고르는가',2),
 (540,'거미줄',4),
 (541,'주문이 많은 요리점',8),
 (542,'목걸이',8),
 (543,'법 앞에서',3),
 (544,'뚱뚱이와 홀쭉이',2),
 (545,'공주와 완두콩',2)
 on conflict(id) do update set title=excluded.title,pages=excluded.pages;
insert into public.ddok_catalog(id,name,price) values
 ('PN0','접힌 스티커',200),('PN1','타원 스티커',200),('PN2','테이프 스티커',250),
 ('PN3','체크 스티커',250),('PN4','클립 스티커',250),('PN5','하트 스티커',300),
 ('PN6','스프링 노트',300),('PN7','마스킹 스티커',300),('PN8','말풍선 스티커',350),
 ('HL0','펜',150),('HL1','마커',200),('HL2','연필',150),('HL3','테마펜',250),('HL4','붓펜',300),('HL5','점선펜',250),
 ('BM0','리본',150),('BM1','깃발',150),('BM2','탭',200),('BM3','화살표',200),
 ('TH0','기본',0),('TH1','새벽',500),('TH2','숲',500),('TH3','노을',600)
 on conflict(id) do update set name=excluded.name,price=excluded.price;

alter table public.ddok_states enable row level security;
alter table public.ddok_wallets enable row level security;
alter table public.ddok_point_events enable row level security;
alter table public.ddok_owned_items enable row level security;
alter table public.ddok_read_days enable row level security;
alter table public.ddok_catalog enable row level security;
alter table public.ddok_books enable row level security;
revoke all on public.ddok_states,public.ddok_wallets,public.ddok_point_events,public.ddok_owned_items,public.ddok_read_days,public.ddok_catalog,public.ddok_books from anon,authenticated;
grant select on public.ddok_states,public.ddok_wallets,public.ddok_point_events,public.ddok_owned_items,public.ddok_read_days,public.ddok_catalog,public.ddok_books to authenticated;
drop policy if exists ddok_own on public.ddok_states;
create policy ddok_own on public.ddok_states for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists ddok_own on public.ddok_wallets;
create policy ddok_own on public.ddok_wallets for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists ddok_own on public.ddok_point_events;
create policy ddok_own on public.ddok_point_events for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists ddok_own on public.ddok_owned_items;
create policy ddok_own on public.ddok_owned_items for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists ddok_own on public.ddok_read_days;
create policy ddok_own on public.ddok_read_days for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists ddok_catalog_read on public.ddok_catalog;
create policy ddok_catalog_read on public.ddok_catalog for select to authenticated using (true);
drop policy if exists ddok_books_read on public.ddok_books;
create policy ddok_books_read on public.ddok_books for select to authenticated using (true);

-- 내부 함수는 API 호출 권한을 주지 않아요.
create or replace function public.ddok_private_pages(p_user uuid)
returns table(book_id integer,page_no integer) language sql stable security definer set search_path='' as $$
 select b.id,split_part(k,'-',2)::integer
 from public.ddok_states s,
 lateral jsonb_object_keys(case when jsonb_typeof(s.state#>'{reading,RDY,p}')='object' then s.state#>'{reading,RDY,p}' else '{}'::jsonb end) k
 join public.ddok_books b on b.id=case when k ~ '^[0-9]{1,4}-[0-9]{1,5}$' then split_part(k,'-',1)::integer end
 where s.user_id=p_user and s.state#>>'{reading,RDY,d}'=to_char(now() at time zone 'Asia/Seoul','YYYY.MM.DD')
 and case when k ~ '^[0-9]{1,4}-[0-9]{1,5}$' then split_part(k,'-',2)::integer else 0 end between 1 and b.pages
$$;
create or replace function public.ddok_save_state(p_state jsonb,p_revision bigint)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r bigint;
begin
 if u is null then raise exception 'login_required' using errcode='42501'; end if;
 if p_state is null or jsonb_typeof(p_state)<>'object' or p_state->>'version' is distinct from '1'
 or octet_length(p_state::text)>5242880 or p_revision is null or p_revision<0 then
  raise exception 'invalid_state' using errcode='22023';
 end if;
 insert into public.ddok_states(user_id) values(u) on conflict do nothing;
 update public.ddok_states set state=p_state,revision=revision+1,updated_at=now()
 where user_id=u and revision=p_revision returning revision into r;
 if r is null then raise exception 'state_conflict' using errcode='40001'; end if;
 if exists(select 1 from public.ddok_private_pages(u)) then
  insert into public.ddok_read_days(user_id,day) values(u,(now() at time zone 'Asia/Seoul')::date) on conflict do nothing;
 end if;
 return jsonb_build_object('revision',r);
end $$;

create or replace function public.ddok_private_wallet(p_user uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
  'balance',coalesce((select balance from public.ddok_wallets where user_id=p_user),0),
  'owned',coalesce((select jsonb_object_agg(item_id,1) from public.ddok_owned_items where user_id=p_user),'{}'::jsonb),
  'points',coalesce((select jsonb_agg(jsonb_build_object('amount',e.amount,'label',e.label,'day',to_char(e.day,'YYYY.MM.DD'),'at',e.created_at) order by e.created_at desc,e.event_key)
   from (select * from public.ddok_point_events where user_id=p_user and amount<>0 order by created_at desc,event_key limit 500) e),'[]'::jsonb),
  'day',jsonb_build_object('d',to_char(now() at time zone 'Asia/Seoul','YYYY.MM.DD'),
   'act',coalesce((select sum(greatest(amount,0)) from public.ddok_point_events where user_id=p_user and day=(now() at time zone 'Asia/Seoul')::date),0),
   'got',coalesce((select jsonb_object_agg(mission,amount) from public.ddok_point_events where user_id=p_user and day=(now() at time zone 'Asia/Seoul')::date and mission is not null),'{}'::jsonb)))
$$;
create or replace function public.ddok_wallet()
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null then raise exception 'login_required' using errcode='42501'; end if;
 insert into public.ddok_wallets(user_id) values(u) on conflict do nothing;
 return public.ddok_private_wallet(u);
end $$;

create or replace function public.ddok_claim_point(p_mission text,p_day text,p_book integer default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); d date:=(now() at time zone 'Asia/Seoul')::date;
 reward integer; earned integer; granted integer; title text; event text; goal integer; pages_read integer; snapshot jsonb;
begin
 if u is null then raise exception 'login_required' using errcode='42501'; end if;
 if p_day is distinct from to_char(d,'YYYY.MM.DD') then raise exception 'reward_expired' using errcode='22023'; end if;
 select x.p,x.n into reward,title from (values
  ('first',20,'첫 쪽 읽기'),('jeong',50,'오늘의 독서 목표'),
  ('streak',60,'3일 연속 읽기'),('done',100,'완독')
 ) x(k,p,n) where x.k=p_mission;
 if reward is null then raise exception 'invalid_mission' using errcode='22023'; end if;
 insert into public.ddok_wallets(user_id) values(u) on conflict do nothing;
 perform 1 from public.ddok_wallets where user_id=u for update;
 event:='reward:'||p_day||':'||p_mission;
 if exists(select 1 from public.ddok_point_events where user_id=u and event_key=event) then
  return public.ddok_private_wallet(u)||jsonb_build_object('granted',0,'duplicate',true);
 end if;
 if p_mission in ('first','jeong') then
  select count(distinct (book_id,page_no)) into pages_read from public.ddok_private_pages(u);
  goal:=1;
  if p_mission='jeong' then
   select daily_goal into goal from public.member_settings where id=u;
   goal:=greatest(coalesce(goal,10),1);
  end if;
  if pages_read<goal then raise exception 'mission_not_ready' using errcode='22023';end if;
 elsif p_mission='streak' and ((select count(*) from public.ddok_read_days where user_id=u and day between d-2 and d)<3
  or exists(select 1 from public.ddok_point_events where user_id=u and mission='streak' and day>d-3)) then
  raise exception 'mission_not_ready' using errcode='22023';
 elsif p_mission='done' then
  select state into snapshot from public.ddok_states where user_id=u;
  if p_book is null or not exists(select 1 from public.ddok_books b where b.id=p_book
   and case when snapshot#>>array['reading','ST',p_book::text,'pg'] ~ '^[0-9]{1,5}$' then (snapshot#>>array['reading','ST',p_book::text,'pg'])::integer else 0 end>=b.pages) then
   raise exception 'mission_not_ready' using errcode='22023';
  end if;
  if exists(select 1 from public.ddok_point_events where user_id=u and mission='done' and book_id=p_book) then
   return public.ddok_private_wallet(u)||jsonb_build_object('granted',0,'duplicate',true);
  end if;
 end if;
 -- 전환일에는 이전 규칙으로 적립된 내역도 하루 한도에 포함해요.
 select coalesce(sum(greatest(amount,0)),0) into earned from public.ddok_point_events where user_id=u and day=d;
 granted:=greatest(0,least(reward,300-earned));
 insert into public.ddok_point_events(user_id,event_key,amount,label,day,mission,book_id)
 values(u,event,granted,title,d,p_mission,case when p_mission='done' then p_book end);
 update public.ddok_wallets set balance=balance+granted where user_id=u;
 return public.ddok_private_wallet(u)||jsonb_build_object('granted',granted,'duplicate',false);
end $$;

create or replace function public.ddok_buy_item(p_item text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); item public.ddok_catalog%rowtype; funds integer;
begin
 if u is null then raise exception 'login_required' using errcode='42501'; end if;
 select * into item from public.ddok_catalog where id=p_item;
 if not found then raise exception 'unknown_item' using errcode='22023'; end if;
 insert into public.ddok_wallets(user_id) values(u) on conflict do nothing;
 select balance into funds from public.ddok_wallets where user_id=u for update;
 if exists(select 1 from public.ddok_owned_items where user_id=u and item_id=p_item) then return public.ddok_private_wallet(u); end if;
 if funds<item.price then raise exception 'insufficient_points' using errcode='22023'; end if;
 insert into public.ddok_owned_items(user_id,item_id) values(u,p_item);
 insert into public.ddok_point_events(user_id,event_key,amount,label,day)
 values(u,'purchase:'||p_item,-item.price,item.name||' 구매',(now() at time zone 'Asia/Seoul')::date);
 update public.ddok_wallets set balance=balance-item.price where user_id=u;
 return public.ddok_private_wallet(u);
end $$;

revoke all on function public.ddok_private_pages(uuid),public.ddok_private_wallet(uuid) from public,anon,authenticated;
revoke all on function public.ddok_save_state(jsonb,bigint),public.ddok_wallet(),public.ddok_claim_point(text,text,integer),public.ddok_buy_item(text) from public,anon,authenticated;
grant execute on function public.ddok_save_state(jsonb,bigint),public.ddok_wallet(),public.ddok_claim_point(text,text,integer),public.ddok_buy_item(text) to authenticated;
notify pgrst,'reload schema';
commit;
