# dev-init

Windows와 macOS 개발환경을 한 번에 설치한다.

## 설치

### Windows

전체 사용자용으로 설치하므로 PowerShell을 **관리자 권한**으로 열어 실행한다. `winget`이 필요하다.

```powershell
irm https://raw.githubusercontent.com/codestreamkr/dev-init/refs/heads/main/boot.ps1 | iex
```

### macOS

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
| 기존 프로그램 업데이트 생략 | - | `--no-upgrade` |

이미 설치된 프로그램은 Windows에서는 건너뛰고, macOS에서는 업데이트한다.

Windows에서는 전체 사용자용으로 설치한다. JetBrains Toolbox는 전체 사용자용 설치 파일이 없어 현재 사용자에게만 설치한다.

## 설치 목록

| 프로그램 | Windows | macOS |
| --- | :---: | :---: |
| Git, GitHub CLI | O | O |
| Node.js LTS, Java 21, Python 3.14 | O | O |
| JetBrains Toolbox | O | O |
| VS Code, Docker Desktop | O | O |
| Chrome | O | O |
| 클립보드 관리 | Ditto | Maccy |
| PowerShell 7 | O | - |

목록은 아래 파일에서 수정한다. 추천 프로그램은 주석을 해제하면 설치된다.

- Windows: `config/winget/packages.txt`
- macOS: `config/brew/Brewfile`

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

## 문제 해결

| 증상 | 조치 |
| --- | --- |
| 일부 항목 설치 실패 | 마지막에 출력된 실패 목록을 확인하고 다시 실행 |
| `winget.exe`를 인식할 수 없음 | PowerShell을 새로 열고 다시 실행 |
| `install.ps1` 실행이 정책으로 차단됨 | 위의 `-ExecutionPolicy Bypass` 명령으로 실행 |
