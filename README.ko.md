<p align="center">
  <img src="App/Main/Assets.xcassets/AppIcon.appiconset/icon_256x256@2x.png" width="128" height="128" alt="Toolsmith 아이콘">
</p>

<h1 align="center">Toolsmith</h1>

<p align="center">
  실제로 쓰는 맥 유틸리티만 골라 끼워 쓰는 작은 네이티브 앱.<br>
  기능을 켜고 끄고, 메뉴 막대에 보일 것을 고르고, 필요한 기능은 직접 붙입니다.
</p>

<p align="center">
  <a href="README.md">English</a> · <b>한국어</b>
</p>

<p align="center">
  <img src="docs/images/ko/panel-monitor.png" width="300" alt="시스템 모니터를 보여 주는 메뉴 막대 패널">
  <img src="docs/images/ko/panel-sound.png" width="520" alt="소리 화면을 보여 주는 메뉴 막대 패널">
</p>
<p align="center"><sub>메뉴 막대 패널: 시스템 모니터, 그리고 앱마다 볼륨, 보낼 곳, 효과를 바꾸는 소리 화면.</sub></p>

## 왜 만들었나

구독형 유틸리티 묶음에는 앱이 수십 개 들어 있습니다. 어떤 것은 필요한 일을 거의 하지만 조금 모자라고, 어떤 것은 필요 이상으로 많은 일을 하고, 모두 매달 돈이 나갑니다. Toolsmith 는 그 반대입니다. 앱은 하나이고, 기능은 켜고 끄는 모듈이며, 어떤 기능이든 고치거나 늘릴 수 있게 소스가 열려 있습니다. 끈 기능은 정말로 아무것도 하지 않습니다. 백그라운드 작업, 권한 요청, 단축키, 메뉴 항목 모두 없습니다.

앱은 영어와 한국어로 보입니다. 맥의 언어를 따르고, 설정 → 일반 → 언어 에서 직접 고를 수도 있습니다.

## 기능

모든 기능은 설정 → 기능 에서 끌 수 있는 모듈입니다.

- **입력창.** 어디서든 <kbd>⌥</kbd> <kbd>Space</kbd> 로 어두운 유리 입력창을 띄웁니다. 앱을 열고, 동작을 이름으로 찾아 실행하고(초성 검색 됨), <kbd>⌘</kbd> + 숫자로 그 줄을 바로 실행합니다. 모든 단축키를 바꿀 수 있습니다.
- **클립보드 기록.** <kbd>⌥</kbd> <kbd>V</kbd> 로 복사한 글, 링크, 그림, 파일을 미리보기와 함께 엽니다. 찾고, 고정하고, 쓰던 앱에 붙이고, 그림에는 화살표와 상자와 글을 얹습니다(<kbd>⌘</kbd> <kbd>E</kbd>). 비밀번호, 제외한 앱, 아이폰에서 복사한 것은 남기지 않습니다. 기록은 직접 지우거나 보관 기간을 정할 때까지 이 맥에만 남습니다.
<p align="center">
  <img src="docs/images/ko/launcher.png" width="560" alt="화면 배치를 찾는 입력창">
</p>
<p align="center"><sub>입력창: 이름 일부를 한국어나 영어로 치고 ↵ 나 ⌘ + 숫자를 누릅니다.</sub></p>

<p align="center">
  <img src="docs/images/ko/clipboard.png" width="820" alt="클립보드 기록">
</p>
<p align="center"><sub>클립보드 기록(⌥V): 복사한 것을 최근 순으로, 복사한 앱과 함께 보여 줍니다.</sub></p>

- **선반.** 무엇이든 끌기 시작하면 화면 가장자리에 선반이 나타납니다. 파일, 폴더, 글, 링크, 이미지를 올려 두었다가 필요한 곳으로 끌어 놓습니다. 여러 파일을 한꺼번에 놓으면 묶음 하나로 다닙니다. 파일은 원래 자리에 그대로 있고(옮기면 선반이 따라갑니다), 훑어보기, Finder 에서 보기, 고정, 복사는 오른쪽 클릭으로 합니다. 입력창에서 클립보드를 선반에 올릴 수도 있습니다. 켜기 전까지는 꺼져 있습니다.
- **스니펫.** 자주 쓰는 문장을 저장해 쓰던 앱에 바로 붙입니다. `{이름}` 을 넣으면 붙일 때 값을 묻습니다.
- **화면 나누기.** 절반, 3분의 1, 4분의 1, 가운데, 다음 화면, 되돌리기 등 18가지 배치를 입력창이나 단축키로.
- **화면 캡처와 녹화.** 영역, 창, 전체 화면, 스크롤 캡처, 주석, 글자 인식, 색 고르기, 픽셀 자, MP4 와 GIF 녹화.
- **AI 답변.** 입력창에서 <kbd>.</kbd> 을 치고 물으면 웹을 검색해 출처와 함께 답합니다. 본인의 [OpenRouter](https://openrouter.ai) 키를 키체인에 두고 씁니다.
- **시스템 모니터.** 메뉴 막대에 CPU, 메모리, 디스크, 네트워크, 배터리, 온도와 전력. 패널에서는 코어별 부하, 많이 쓰는 앱, 전원 흐름, 센서, Wi-Fi·VPN, 28일까지의 기록.
- **사용 시간.** 앱마다 얼마나 썼는지 시간대별, 주간으로. 이 맥에만 기록하고 90일 뒤 지웁니다.
- **배터리 충전 제한.** 한도까지 충전한 뒤에는 어댑터로 항해합니다(충전도 방전도 하지 않음). 배터리가 한도보다 몇 포인트 내려가야 다시 충전하고, 한도를 잔량보다 낮추면 줄이지 않고 그 자리에서 멈춥니다. 방전과 100% 충전은 고를 때만 합니다. 작은 관리자 도우미가 펌웨어의 스위치나 macOS 의 충전 제한으로 일을 합니다.
- **빠른 스위치.** 정한 시간 동안, 또는 끌 때까지 맥이 잠들지 않게 하고, macOS 의 에너지 모드(자동, 저전력, 고성능)를 바꾸고, 화면을 검게 하고 키보드를 잠가 닦습니다(<kbd>esc</kbd> 를 길게 누르면 끝). 에너지 모드는 충전 제한과 같은 작은 도우미가 바꿉니다.
- **모니터.** 모니터마다 해상도(HiDPI 와 시스템 설정에 안 보이는 해상도 포함), 주사율, 회전, 주 모니터, 미러링, 연결된 채로 끄기. 외장 모니터의 밝기와 대비를 DDC 로 바꾸고 키보드의 밝기 키로도 바꿉니다. DDC 에 응답하지 않는 모니터는 화면을 어둡게 해서 밝기를 낮춥니다. 화면 공유, 정해진 크기로 녹화하기, 모니터 없는 맥에 쓸 가상 모니터를 붙이고, 어느 모니터든 HiDPI 가상 모니터를 거쳐 원하는 크기로 선명하게 그립니다. 켜기 전까지는 꺼져 있습니다.

### 하나의 메뉴 막대 패널

메뉴 막대의 어느 항목을 눌러도 같은 패널이 그 기능 화면으로 열립니다(모니터, 최근 복사, 캡처 동작). 어떤 항목을 어떤 순서와 모양(아이콘, 수치, 그래프)으로 보일지, 한 칸으로 묶을지를 설정 → 메뉴 막대 에서 미리보기를 보며 고릅니다.

<p align="center">
  <img src="docs/images/ko/settings-features.png" width="410" alt="설정, 기능">
  <img src="docs/images/ko/settings-menu-bar.png" width="410" alt="설정, 메뉴 막대">
</p>
<p align="center"><sub>설정 → 기능 에서 기능을 통째로 켜고 끄고, 설정 → 메뉴 막대 에서 항목, 순서, 모양을 고릅니다.</sub></p>

## 설치

**macOS 26 이상**, **애플 실리콘** 맥이 필요합니다.

[Homebrew](https://brew.sh) 로 설치:

```sh
brew tap kimjisub/tap
brew trust kimjisub/tap   # Homebrew 는 다른 사람의 tap 을 한 번 믿어 달라고 합니다
brew install --cask toolsmith
```

직접 설치:

1. [Releases](https://github.com/kimjisub/toolsmith/releases) 에서 최신 `Toolsmith-<버전>.dmg` 를 받습니다.
2. 열어서 **Toolsmith** 를 응용 프로그램 폴더로 끌어 놓습니다.
3. 실행하면 짧은 안내가 손쉬운 사용(화면 나누기와 붙여넣기)과 선택 권한을 묻습니다.

배포판은 Developer ID 로 서명하고 애플 공증을 받았으며, 이 저장소의 릴리스에서 스스로 업데이트합니다(설정 → 정보 에서 끌 수 있습니다).

## 명령줄

앱 안에 명령줄 도구 `toolsmith` 가 들어 있어 앱의 버튼과 같은 일을 합니다(cask 가 PATH 에 연결합니다. 아니면 `/Applications/Toolsmith.app/Contents/Helpers/toolsmith`). 실행 중인 앱에 말을 걸고(안 떠 있으면 띄움), 같은 사용자만 쓸 수 있습니다.

```sh
toolsmith status                     # 판과 동작 중인 기능
toolsmith charge status [--json]     # 배터리 상태, 한도, 도우미, 다른 충전 앱
toolsmith charge limit 80            # 50-100, 또는 off
toolsmith charge sailing 5           # 2, 5, 10, 15, 20 포인트
toolsmith charge discharge on|off
toolsmith charge topup on|off
toolsmith charge helper install --wait
toolsmith charge helper uninstall
toolsmith display list [--json]      # 모니터마다 해상도, 주사율, 회전, 밝기
toolsmith display mode 3 2560x1440@60
toolsmith display brightness main 70
toolsmith display virtual add 1920x1080 --hidpi
toolsmith display scale 3 3200x1800  # 원하는 크기로 그리기, off 로 풀기
toolsmith shelf add ~/Downloads/a.pdf b.png   # 선반에 파일 올리기(묶음 하나)
toolsmith shelf list [--json]
```

나머지는 `toolsmith <명령> --help` 에 있습니다. 도우미 설치에는 시스템 설정 → 일반 → 로그인 항목에서 사람이 한 번 허용해야 합니다. macOS 는 프로그램이 이 허용을 대신하지 못하게 합니다. 종료 코드는 0 완료, 1 거절이나 실패, 2 이해하지 못함입니다. 출력은 스크립트가 읽기 쉽도록 영어입니다.

코딩 에이전트가 이 도구를 다룰 때는 [skills/toolsmith-cli/SKILL.md](skills/toolsmith-cli/SKILL.md) 를 읽게 하세요. 명령, 도우미 허용 단계, 한도의 동작, `pmset` 으로 실제 상태를 확인하는 법, 모니터 명령이 있습니다.

## 개인정보

- 앱이 기록하는 것(클립보드 기록, 스니펫, 사용 시간, 모니터 기록, 설정)은 모두 `~/Library/Application Support/kim.jisub.toolsmith` 에만 있고 본인만 읽을 수 있습니다.
- 네트워크: AI 질문은 물을 때만 OpenRouter 로, 네트워크 자세히 보기는 공인 IP 를 Cloudflare 에 물을 수 있고(끌 수 있음), 업데이트 확인은 이 저장소의 릴리스를 읽습니다. 그 밖에는 맥 밖으로 나가는 것이 없고, 사용 통계도 없습니다.
- 시스템 모니터는 관리자 권한 없이 macOS 가 허락하는 것만 읽습니다. 예전 맥을 위한 충전 도우미는 직접 설치할 때만 돌고, 정해진 명령만 받습니다.

## 소스에서 빌드

```bash
brew install xcodegen
scripts/build.sh --test          # 개발 빌드와 테스트
open build/Release/Toolsmith.app
scripts/build.sh --release       # 배포와 같은 빌드(개발 도구 없음)
```

Xcode 프로젝트는 `project.yml` 에서 만들어집니다. 순수 로직은 `App/Kit`(XCTest), 앱과 화면은 `App/Main`, 충전 도우미는 `App/Helper` 에 있습니다.

직접 서명해 나눠 주려면 `project.yml` 맨 위의 신원 묶음(`APP_NAME`, `APP_BUNDLE_ID`, `APP_TEAM_ID`, `APP_UPDATE_REPOSITORY`, `APP_COPYRIGHT`)을 바꾸고 `scripts/release.sh` 에 서명 자격을 줍니다([docs/release.md](docs/release.md)).

## 기능 붙이기

기능 하나는 폴더 하나와 `ModuleRegistry` 한 줄입니다. 설정 칸, 단축키, 권한 목록, 메뉴 막대는 모듈이 밝힌 것에서 저절로 따라옵니다. 모듈 안내와 디자인 시스템은 [CONTRIBUTING.md](CONTRIBUTING.md) 에 있습니다.

## 메인테이너

Toolsmith는 [김지섭](https://github.com/kimjisub)과 [이원준](https://github.com/workoutplz)이 함께 만들고 관리합니다.

## 기여

이슈와 풀 리퀘스트를 환영합니다. [CONTRIBUTING.md](CONTRIBUTING.md) 를 보세요. 보안 문제는 [SECURITY.md](SECURITY.md) 에 적힌 대로 비공개로 알려 주세요.

## 라이선스

[MIT](LICENSE) © 2026 Jisub Kim, Wonjun Lee
