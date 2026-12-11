# 똑독 안드로이드 앱

배포용 APK를 열면 [GitHub Pages의 똑독 화면](https://jisoo0222.github.io/reading/Reading_app.html)을 불러와요.
`main`의 화면 수정은 GitHub Pages 배포가 끝나면 앱을 다시 열 때 반영돼요.
서버에 연결할 수 없으면 빌드할 때 APK 안에 담아 둔 화면이 열려요.
안드로이드 코드나 설치 아이콘이 바뀌면 같은 배포용 키로 서명한 새 APK가 필요해요.

## SNS 로그인

카카오와 구글은 휴대폰의 브라우저에서 인증한 뒤 똑독으로 돌아와요.
Supabase Auth의 허용 주소에 `app.dokdok.reader://auth/callback`을 추가해요.
가입 메일과 이메일 변경 확인 뒤 앱에서 이어가려면 `app.dokdok.reader://auth/email-confirm/*`과 `app.dokdok.reader://auth/email-change`도 허용해요.
카카오는 프로필 닉네임을 요청해요. 첫 가입 때는 직접 입력한 이메일의 확인 코드를 입력한 뒤 기본 정보를 설정해요.
이 흐름에는 Supabase의 카카오 이메일 선택 설정과 이메일 변경 템플릿의 확인 코드가 필요해요.

## 휴대폰 알림

Supabase에서 `community.sql`, `social.sql`, `reading-comments.sql`을 적용한 뒤 `supabase/push.sql`을 실행해요.
안드로이드 앱에서 **설정 → 알림 설정 → 휴대폰 알림 받기**를 눌러 기기 권한을 허용하면 책 코멘트, 커뮤니티 반응, 친구 신청을 받을 수 있어요.
앱이 열려 있을 때는 약 30초마다 확인하고, 앱을 닫으면 안드로이드가 배터리와 네트워크 상태에 따라 15분 단위 작업의 실행 시간을 정해요.

## 에뮬레이터에서 실행하기
1. [Android Studio](https://developer.android.com/studio)를 설치하고 실행해요.
2. **Open** → 이 저장소의 `android` 폴더를 선택해요. (처음 열면 Gradle 동기화에 몇 분 걸려요.)
3. 오른쪽 위 **Device Manager**에서 가상 기기를 만들어요. 예: Pixel 7, Android 14(API 34).
4. 초록색 **Run ▶** 버튼을 누르면 에뮬레이터에 '똑독' 앱이 설치되고 실행돼요.

## 고친 내용을 바로 보기 (빌드 없이 새로고침)
1. 컴퓨터 터미널에서 저장소 폴더로 이동해 `node dev-server.js` 를 실행해요. (끄려면 Ctrl + C)
2. Android Studio에서 **Run ▶** 으로 앱을 한 번 실행해요. (이후에는 다시 빌드할 필요 없어요.)
3. `Reading_app.html` 을 고치고 저장하면 에뮬레이터 화면이 자동으로 새로고침돼요.
- 개발 서버는 1분마다 GitHub의 `main` 브랜치에서 최신 `Reading_app.html` 을 확인해 자동으로 내려받아요.
  내 컴퓨터에서 직접 고친 내용을 지키고 싶으면 `node dev-server.js --local` 로 켜요.
- 컴퓨터 브라우저에서 `http://localhost:5173` 을 열어도 같은 화면이 자동 새로고침돼요.
- 개발 서버가 꺼져 있으면 앱은 자기 안에 들어 있는 화면(마지막 빌드 때의 HTML)을 띄워요.
- 이 연결은 디버그 실행에서만 동작하고, 배포용(release) 앱에는 들어가지 않아요.
- 개발 서버 연결은 디버그 전용이지만, Supabase 인증·동기화를 위한 인터넷 권한은 배포용에도 포함돼요. 자동 OS 백업은 사용하지 않아요.
- 실제 휴대폰을 USB로 연결해서 쓸 때는 `adb reverse tcp:5173 tcp:5173` 을 한 번 실행한 뒤,
  `app/build.gradle` 의 `10.0.2.2` 를 `localhost` 로 바꾸면 돼요.

## 앱에서 달라지는 점
- 휴대폰의 **뒤로가기**: 열린 팝업을 닫고, 없으면 앱 안의 '뒤로' 버튼처럼 동작해요. 첫 화면에서는 앱이 닫혀요.
- **프로필 사진 바꾸기**: 휴대폰 갤러리 선택 창이 열려요.
- **저장하기**(문장 카드·독서 유형 카드·스티커): 사진 앱의 `Pictures/DdokDok` 폴더에 저장돼요.
- **공유하기**: 안드로이드 공유 창이 열려요. (지금은 글·링크만 공유돼요.)
- 휴대폰 글자 크기 설정과 상관없이 화면 비율이 유지되도록 글자 확대를 고정했어요.

## 구성

- 출시 대상 API는 Android16(API36)이며 AGP8.10.0·Gradle8.11.1·JDK17을 사용해요. Android SDK36을 설치한 환경에서 release 빌드와 실기기 확인이 필요해요. 시스템 바가 웹 화면을 가리지 않도록 인셋을 적용해요.
- 개인정보 안내·탈퇴 웹페이지는 외부 브라우저로, 이메일 문의는 메일 앱으로 연결해요.
- 패키지 이름: `app.dokdok.reader` / 앱 이름: 똑독 / 최소 Android 8.0(API 26)
- `app/src/main/java/app/dokdok/reader/MainActivity.java`: 웹뷰 화면, 뒤로가기·사진 선택·저장·공유 연결
- `app/src/main/res/drawable/ic_launcher_fg.xml`: 똑독 메인 로고를 담은 앱 설치 아이콘
