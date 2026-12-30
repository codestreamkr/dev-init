# dev-init

Windows와 macOS 개발환경을 한 번에 설치한다.

## Windows

**Windows PowerShell**(PowerShell 7 아님)을 **관리자 권한**으로 열어 실행한다. `winget`이 필요하다.

### 설치

```powershell
irm https://raw.githubusercontent.com/codestreamkr/dev-init/refs/heads/main/boot.ps1 | iex
```

이미 설치된 프로그램은 건너뛴다. 모두 전체 사용자용으로 설치한다.

### 최적화

```powershell
irm https://raw.githubusercontent.com/codestreamkr/dev-init/refs/heads/main/optimize.ps1 | iex
```

처리 목록을 확인하고 승인하면 시작한다. 바꾼 설정의 이전 값은 `문서` 폴더의 `optimize-windows-<날짜>.csv`에 기록한다.

## macOS

```bash
curl -fsSL https://raw.githubusercontent.com/codestreamkr/dev-init/refs/heads/main/boot.sh | bash
```

이미 설치된 프로그램은 업데이트한다. 업데이트하지 않으려면 끝의 `bash`를 `bash -s -- --no-upgrade`로 바꾼다.

## 설치 목록

| 프로그램 | Windows | macOS |
| --- | :---: | :---: |
| Git, GitHub CLI | O | O |
| Node.js LTS, Java 21, Python 3.14 | O | O |
| IntelliJ IDEA, DataGrip | O | O |
| VS Code, Docker Desktop | O | O |
| Notepad++ | O | - |
| Chrome, Claude 앱 | O | O |
| 클립보드 관리 | Ditto | Maccy |
| 메모리 정리 | Mem Reduct | - |
| PowerShell 7.6 LTS | O | - |

목록은 아래 파일에서 수정한다. 추천 프로그램은 주석을 해제하면 설치된다.

- Windows: `config/winget/packages.txt`
- macOS: `config/brew/Brewfile`

## Windows 최적화 목록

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

옵션이 필요하면 아래 형식으로 끝에 붙인다.

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/codestreamkr/dev-init/refs/heads/main/optimize.ps1))) -Preview
```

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
