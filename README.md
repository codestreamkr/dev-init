# dev-init

Windows와 macOS 개발환경을 한 번에 설치한다.

## 설치

### Windows

Windows 11의 PowerShell에서 실행한다. `winget`이 필요하다.

```powershell
irm https://raw.githubusercontent.com/codestreamkr/dev-init/refs/heads/main/boot.ps1 | iex
```

### macOS

카카오톡 설치를 위해 Mac App Store에 먼저 로그인한다.

```bash
curl -fsSL https://raw.githubusercontent.com/codestreamkr/dev-init/refs/heads/main/boot.sh | bash
```

### 저장소를 받은 뒤 실행

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

```bash
bash install.sh
```

| 옵션 | Windows | macOS |
| --- | --- | --- |
| 설치하지 않고 대상만 확인 | `-DryRun` | `--dry-run` |
| AI 기본 설정 생략 | `-SkipAiInit` | `--skip-ai-init` |
| 기존 프로그램 업데이트 생략 | - | `--no-upgrade` |

이미 설치된 프로그램은 Windows에서는 건너뛰고, macOS에서는 업데이트한다.

## 설치 목록

| 프로그램 | Windows | macOS |
| --- | :---: | :---: |
| Git, GitHub CLI | O | O |
| Node.js LTS, Java 21, Python 3.14 | O | O |
| IntelliJ IDEA Ultimate, DataGrip, JetBrains Toolbox | O | O |
| Android Studio, VS Code, Docker Desktop | O | O |
| Chrome, Google Drive, 카카오톡, Discord | O | O |
| Logi Options+, Cloudflare WARP | O | O |
| Claude Code, Codex, Antigravity, Grok, Pi CLI | O | O |
| 클립보드 관리 | Ditto | Maccy |
| PowerShell 7 | O | - |
| 네이버 MYBOX (macOS 14 이상) | - | O |

목록은 아래 파일에서 수정한다. 추천 프로그램은 주석을 해제하면 설치된다. Codex를 제외한 AI CLI와 MYBOX는 `scripts`의 설치 스크립트에서 관리한다.

- Windows: `config/winget/packages.txt`
- macOS: `config/brew/Brewfile`

## AI 기본 설정

CLI 설치 후 [ai-comm-init](https://github.com/codestreamkr/ai-comm-init)으로 공통 지침과 스킬을 연결한다. 기존 개인 설정은 유지한다.

다시 설정하려면 완료 기록을 삭제하고 설치를 다시 실행한다.

- Windows: `%LOCALAPPDATA%\dev-init\ai-comm-init.initialized`
- macOS: `~/.local/state/dev-init/ai-comm-init.initialized`

## Windows 최적화 (선택)

설치와 별도로 실행한다. 처리 목록을 확인하고 승인하면 시작한다.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\optimize-windows.ps1
```

| 항목 | 처리 |
| --- | --- |
| 위젯 | 끄기, 패키지 제거 |
| OneDrive | 앱 삭제 |
| Edge | 시작 부스트, 백그라운드 실행 끄기 |
| 진단 데이터 | 필수 데이터만 전송, DiagTrack 서비스 끄기 |
| 시각 효과 | 투명 효과 끄기, 최적 성능 (글꼴 다듬기만 유지) |
| 추천/광고 | 시작 메뉴 추천과 계정 알림, 광고 ID, 맞춤형 환경, 검색 하이라이트 끄기 |
| 클라우드 콘텐츠 검색 | 끄기 |
| 개인 설정 | 온라인 음성 인식, 타이핑/필기, 언어 목록 제공 끄기 |
| 배달 최적화 | 업데이트 P2P 공유 끄기 |
| 저장소 센스 | 켜기 |

| 옵션 | 설명 |
| --- | --- |
| `-Preview` | 변경하지 않고 확인만 |
| `-KeepWidgets` | 위젯 유지 |
| `-KeepOneDrive` | OneDrive 유지 |
| `-Yes` | 승인 질문 생략 |

## 설치 후 직접 할 일

- 각 앱과 AI CLI 로그인, API 키 설정
- Google Drive 등 동기화 폴더 선택
- Logi Options+ 권한 설정과 재부팅

## 문제 해결

| 증상 | 조치 |
| --- | --- |
| 일부 항목 설치 실패 | 마지막에 출력된 실패 목록을 확인하고 다시 실행 |
| `winget.exe`를 인식할 수 없음 | PowerShell을 새로 열고 다시 실행 |
| `install.ps1` 실행이 정책으로 차단됨 | 위의 `-ExecutionPolicy Bypass` 명령으로 실행 |
| Claude 설치 중 인증서 오류 | 시스템 시간, 회사 프록시 인증서 확인 |
| AI 설정에서 심볼릭 링크 오류 (Windows) | 개발자 모드를 켜고 다시 실행 |
