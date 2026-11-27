# MiniCaffeine

맥이 잠들지 않게 해 주는 macOS 메뉴바 앱입니다. Swift 파일 하나로 되어 있고 Xcode 프로젝트 없이 빌드합니다.

## 기능

- **좌클릭**: 카페인 켜기/끄기. 채워진 커피잔이면 켜짐, 빈 잔이면 꺼짐입니다.
- **우클릭** (또는 ⌃+클릭): 메뉴 열기. 맨 위에 현재 상태와 남은 시간이 표시됩니다.
- **지속 시간**: 무제한, 15분, 30분, 1시간, 2시간, 5시간. 고르면 그 시간으로 바로 켜집니다.
- **화면 잠금 시 자동 꺼짐**: ⌃⌘Q로 화면을 직접 잠그면 카페인도 함께 꺼집니다.

## 설정

메뉴에서 바로 바꿀 수 있습니다.

| 항목 | 기본값 | 설명 |
| --- | --- | --- |
| 디스플레이 잠자기도 방지 | 켜짐 | 끄면 시스템 잠자기만 막고 화면은 꺼질 수 있습니다. |
| 앱 실행 시 자동으로 켜기 | 켜짐 | 앱을 시작하면 카페인이 바로 켜집니다. |
| 잠금 해제 시 다시 켜기 | 꺼짐 | 잠금으로 꺼진 카페인을 잠금 해제 후 다시 켭니다. |
| 로그인 시 실행 | 꺼짐 | 로그인할 때 앱을 자동으로 실행합니다. |

## 빌드와 실행

macOS 13 이상과 Xcode Command Line Tools(`swiftc`)가 필요합니다.

```bash
./build.sh
open ~/Applications/MiniCaffeine.app
```

앱은 기본으로 `~/Applications/MiniCaffeine.app`에 만들어집니다. 다른 위치에 만들려면 경로를 인자로 넘깁니다.

```bash
./build.sh /Applications/MiniCaffeine.app
```

로그인 시 실행은 터미널에서도 켜고 끌 수 있습니다.

```bash
~/Applications/MiniCaffeine.app/Contents/MacOS/MiniCaffeine --enable-login-item
~/Applications/MiniCaffeine.app/Contents/MacOS/MiniCaffeine --disable-login-item
```

다시 빌드하면 서명이 바뀌어 로그인 항목 등록이 풀릴 수 있습니다. 그럴 때는 다시 켜 주세요.

## 동작 방식

- 잠자기 방지는 IOKit 전원 assertion(`PreventUserIdleDisplaySleep` 또는 `PreventUserIdleSystemSleep`)으로 겁니다. 아래 명령으로 확인할 수 있습니다.

  ```bash
  pmset -g assertions | grep MiniCaffeine
  ```

- 화면 잠금은 `com.apple.screenIsLocked` 알림으로 감지합니다. 직전 10초 안에 키보드·마우스 입력이 있었던 잠금만 사용자가 직접 잠근 것으로 보고, 유휴 상태에서 시스템이 자동으로 잠근 경우에는 카페인을 끄지 않습니다.
- 앱을 종료하면 assertion도 함께 해제됩니다.
