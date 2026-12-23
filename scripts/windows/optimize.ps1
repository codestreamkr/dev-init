# Windows 11 최적화 스크립트 (Windows PowerShell 5.1 / PowerShell 7)
# 미리보기: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\optimize.ps1 -Preview
# 실제 적용: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\optimize.ps1
# 한글이 깨지지 않도록 이 파일은 "UTF-8 (BOM)"으로 저장한다.

[CmdletBinding()]
param(
    [switch]$Yes,             # 승인 질문 없이 바로 시작
    [switch]$Preview,         # 변경하지 않고 현재값과 목표값만 출력
    [switch]$KeepWidgets,     # 위젯 유지
    [switch]$KeepOneDrive     # OneDrive 유지 (기본값은 삭제)
)

$ErrorActionPreference = "Stop"
$script:Failed = @()
$script:Changes = @()

$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

# 처리 목록을 보여주고 승인을 받는다. 승인 전에는 아무것도 변경하지 않는다.
if (-not $Preview -and -not $Yes) {
    $Tasks = @()
    if (-not $KeepWidgets) { $Tasks += "위젯: 끄기, Windows Web Experience Pack 제거" }
    if (-not $KeepOneDrive) { $Tasks += "OneDrive: 앱 삭제" }
    $Tasks += @(
        "Edge: 시작 부스트, 백그라운드 실행 끄기"
        "진단 데이터: 필수 데이터만 전송, DiagTrack 서비스 중지 및 사용 안 함"
        "투명 효과: 끄기"
        "추천/광고: 시작 메뉴 추천과 계정 알림, 광고 ID, 맞춤형 환경, 검색 하이라이트 끄기"
        "시스템 성능 옵션: 최적 성능 (글꼴 가장자리 다듬기만 유지)"
        "클라우드 콘텐츠 검색: Microsoft 계정, 회사/학교 계정 끄기"
        "개인 설정: 온라인 음성 인식, 타이핑/필기, 언어 목록 제공 끄기"
        "배달 최적화: 업데이트 P2P 공유 끄기"
        "저장소 센스: 켜기"
    )

    Write-Host "=== Windows 11 최적화: 처리 목록 ===" -ForegroundColor Cyan
    for ($i = 0; $i -lt $Tasks.Count; $i++) { Write-Host ("{0,3}. {1}" -f ($i + 1), $Tasks[$i]) }

    while ($true) {
        Write-Host "`n위 작업을 시작할까요? [Y/n] " -ForegroundColor Yellow -NoNewline
        $Answer = [Console]::In.ReadLine()
        # 입력할 수 없는 환경(null)은 승인으로 보지 않는다.
        if ($null -eq $Answer -or $Answer.Trim() -match "^(n|no)$") {
            Write-Host "취소했습니다. 변경한 항목은 없습니다."
            return
        }
        if ($Answer.Trim() -match "^(y|yes)?$") { break }
        Write-Host "Y 또는 n을 입력하세요."
    }
}

# 관리자가 아니면 권한을 요청해 새 창에서 다시 실행한다.
if (-not $IsAdmin -and -not $Preview) {
    $Arguments = @("-NoProfile", "-NoExit", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-Yes")
    foreach ($Name in "KeepWidgets", "KeepOneDrive") {
        if ((Get-Variable $Name -ValueOnly)) { $Arguments += "-$Name" }
    }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $Arguments
    return
}

function Invoke-Step {
    param([string]$Name, [scriptblock]$Action)

    Write-Host "`n[$Name]" -ForegroundColor Yellow
    try { & $Action }
    catch {
        Write-Host "  실패: $($_.Exception.Message)" -ForegroundColor Red
        $script:Failed += $Name
    }
}

function Set-RegValue {
    param([string]$Path, [string]$Name, [int]$Value)

    $Item = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    $Old = if ($Item) { $Item.$Name } else { $null }
    if ($null -ne $Old -and $Old -eq $Value) {
        Write-Host "  이미 적용됨: $Name = $Value" -ForegroundColor DarkGray
        return
    }

    $OldText = if ($null -eq $Old) { "(없음)" } else { "$Old" }
    Write-Host "  $Name : $OldText -> $Value"
    if ($Preview) { return }

    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null
    $script:Changes += [pscustomobject]@{ Path = $Path; Name = $Name; Old = $OldText; New = $Value }
}

$Policies = "HKLM:\SOFTWARE\Policies\Microsoft"
$User = "HKCU:\Software\Microsoft\Windows\CurrentVersion"

Write-Host "=== Windows 11 최적화 $(if ($Preview) { '(미리보기)' }) ===" -ForegroundColor Cyan

if (-not $KeepWidgets) {
    Invoke-Step "위젯 끄기" {
        # TaskbarDa는 Windows가 스크립트의 변경을 막을 수 있어 공식 정책을 사용한다.
        Set-RegValue "$Policies\Dsh" "AllowNewsAndInterests" 0
        $Packages = @(Get-AppxPackage -Name "MicrosoftWindows.Client.WebExperience")
        if ($Packages.Count -eq 0) { Write-Host "  이미 제거됨: Windows Web Experience Pack" -ForegroundColor DarkGray }
        foreach ($Package in $Packages) {
            Write-Host "  제거: $($Package.PackageFullName)"
            if (-not $Preview) { Remove-AppxPackage -Package $Package.PackageFullName }
        }
    }
}

if (-not $KeepOneDrive) {
    Invoke-Step "OneDrive 삭제" {
        # 바탕 화면, 문서, 사진이 OneDrive 폴더에 연결된 상태로 삭제하면 파일을 찾기 어려워진다.
        foreach ($Folder in "Desktop", "MyDocuments", "MyPictures") {
            $FolderPath = [Environment]::GetFolderPath($Folder)
            if ($FolderPath -match "\\OneDrive[^\\]*(\\|$)") {
                throw "$FolderPath 폴더가 OneDrive에 연결되어 있습니다. OneDrive 백업을 먼저 해제하세요."
            }
        }

        $Found = $false
        winget.exe list --id Microsoft.OneDrive --exact --accept-source-agreements --disable-interactivity | Out-Null
        $ExitCode = $LASTEXITCODE
        if ($ExitCode -eq 0) {
            $Found = $true
            Write-Host "  제거: Microsoft.OneDrive"
            if (-not $Preview) {
                winget.exe uninstall --id Microsoft.OneDrive --exact --silent --accept-source-agreements --disable-interactivity
                if ($LASTEXITCODE -ne 0) { throw "winget 종료 코드 $LASTEXITCODE" }
            }
        }
        elseif ($ExitCode -ne -1978335212) {
            # -1978335212 (0x8A150014): 설치된 패키지 없음
            throw "winget 조회 종료 코드 $ExitCode"
        }

        foreach ($Package in @(Get-AppxPackage -Name "Microsoft.OneDriveSync")) {
            $Found = $true
            Write-Host "  제거: $($Package.PackageFullName)"
            if (-not $Preview) { Remove-AppxPackage -Package $Package.PackageFullName }
        }
        if (-not $Found) { Write-Host "  이미 제거됨: OneDrive" -ForegroundColor DarkGray }
    }
}

Invoke-Step "Edge 백그라운드 실행과 시작 부스트 끄기" {
    Set-RegValue "$Policies\Edge" "StartupBoostEnabled" 0
    Set-RegValue "$Policies\Edge" "BackgroundModeEnabled" 0
}

Invoke-Step "진단 데이터 최소화" {
    # Pro/Home은 0을 지정해도 1(필수 데이터)로 동작한다.
    Set-RegValue "$Policies\Windows\DataCollection" "AllowTelemetry" 0
    $Service = Get-Service -Name DiagTrack -ErrorAction SilentlyContinue
    if ($Service -and $Service.StartType -ne "Disabled") {
        Write-Host "  DiagTrack : $($Service.StartType) -> Disabled"
        if (-not $Preview) {
            Set-Service -Name DiagTrack -StartupType Disabled
            Stop-Service -Name DiagTrack -Force
            $script:Changes += [pscustomobject]@{ Path = "Service"; Name = "DiagTrack"; Old = "$($Service.StartType)"; New = "Disabled" }
        }
    }
    else { Write-Host "  이미 적용됨: DiagTrack" -ForegroundColor DarkGray }
}

Invoke-Step "투명 효과 끄기" {
    Set-RegValue "$User\Themes\Personalize" "EnableTransparency" 0
}

Invoke-Step "추천, 광고, 검색 하이라이트 끄기" {
    Set-RegValue "$User\Explorer\Advanced" "Start_IrisRecommendations" 0
    Set-RegValue "$User\Explorer\Advanced" "Start_AccountNotifications" 0
    Set-RegValue "$User\AdvertisingInfo" "Enabled" 0
    Set-RegValue "$User\Privacy" "TailoredExperiencesWithDiagnosticDataEnabled" 0
    Set-RegValue "$User\SearchSettings" "IsDynamicSearchBoxEnabled" 0
}

Invoke-Step "시각 효과: 최적 성능 + 글꼴 가장자리 다듬기" {
    # sysdm.cpl > 고급 > 성능. 화면 효과는 Windows API로 바꿔야 바로 반영된다.
    if (-not ("DevInit.Spi" -as [type])) {
        Add-Type -Namespace DevInit -Name Spi -MemberDefinition @"
[DllImport("user32.dll", SetLastError = true)]
public static extern bool SystemParametersInfo(uint action, uint param, ref int value, uint flags);
[DllImport("user32.dll", SetLastError = true)]
public static extern bool SystemParametersInfo(uint action, uint param, IntPtr value, uint flags);
[DllImport("user32.dll", SetLastError = true)]
public static extern bool SystemParametersInfo(uint action, uint param, [In, Out] int[] value, uint flags);
"@
    }

    # Param, Value: 변경할 때 API에 넘기는 값 (항목마다 값을 받는 자리가 다름)
    $Effects = @(
        @{ Name = "메뉴 애니메이션";          Get = 0x1002; Set = 0x1003; Target = 0; Param = 0; Value = 0 }
        @{ Name = "콤보 상자 애니메이션";     Get = 0x1004; Set = 0x1005; Target = 0; Param = 0; Value = 0 }
        @{ Name = "목록 부드러운 스크롤";     Get = 0x1006; Set = 0x1007; Target = 0; Param = 0; Value = 0 }
        @{ Name = "메뉴 선택 페이드";         Get = 0x1014; Set = 0x1015; Target = 0; Param = 0; Value = 0 }
        @{ Name = "도구 설명 애니메이션";     Get = 0x1016; Set = 0x1017; Target = 0; Param = 0; Value = 0 }
        @{ Name = "마우스 포인터 그림자";     Get = 0x101A; Set = 0x101B; Target = 0; Param = 0; Value = 0 }
        @{ Name = "창 그림자";                Get = 0x1024; Set = 0x1025; Target = 0; Param = 0; Value = 0 }
        @{ Name = "창 내부 애니메이션";       Get = 0x1042; Set = 0x1043; Target = 0; Param = 0; Value = 0 }
        @{ Name = "끄는 동안 창 내용 표시";   Get = 0x26;   Set = 0x25;   Target = 0; Param = 0; Value = 0 }
        @{ Name = "글꼴 가장자리 다듬기";     Get = 0x4A;   Set = 0x4B;   Target = 1; Param = 1; Value = 0 }
        @{ Name = "글꼴 방식(2=ClearType)";   Get = 0x200A; Set = 0x200B; Target = 2; Param = 0; Value = 2 }
    )
    foreach ($Effect in $Effects) {
        [int]$Current = 0
        if (-not [DevInit.Spi]::SystemParametersInfo($Effect.Get, 0, [ref]$Current, 0)) { throw "$($Effect.Name) 조회 실패" }
        if ($Current -eq $Effect.Target) {
            Write-Host "  이미 적용됨: $($Effect.Name) = $Current" -ForegroundColor DarkGray
            continue
        }
        Write-Host "  $($Effect.Name) : $Current -> $($Effect.Target)"
        if ($Preview) { continue }
        if (-not [DevInit.Spi]::SystemParametersInfo($Effect.Set, $Effect.Param, [IntPtr]$Effect.Value, 3)) { throw "$($Effect.Name) 변경 실패" }
        $script:Changes += [pscustomobject]@{ Path = "SystemParametersInfo"; Name = $Effect.Name; Old = "$Current"; New = $Effect.Target }
    }

    # 창 최소화/최대화 애니메이션은 구조체로 조회(0x48), 변경(0x49)한다.
    [int[]]$Window = 8, 0
    if (-not [DevInit.Spi]::SystemParametersInfo(0x48, 8, $Window, 0)) { throw "창 최소화/최대화 애니메이션 조회 실패" }
    if ($Window[1] -eq 0) { Write-Host "  이미 적용됨: 창 최소화/최대화 애니메이션 = 0" -ForegroundColor DarkGray }
    else {
        Write-Host "  창 최소화/최대화 애니메이션 : $($Window[1]) -> 0"
        if (-not $Preview) {
            [int[]]$Off = 8, 0
            if (-not [DevInit.Spi]::SystemParametersInfo(0x49, 8, $Off, 3)) { throw "창 최소화/최대화 애니메이션 변경 실패" }
            $script:Changes += [pscustomobject]@{ Path = "SystemParametersInfo"; Name = "MinAnimate"; Old = "$($Window[1])"; New = 0 }
        }
    }

    Set-RegValue "$User\Explorer\VisualEffects" "VisualFXSetting" 3   # 사용자 지정
    Set-RegValue "$User\Explorer\Advanced" "TaskbarAnimations" 0
    Set-RegValue "$User\Explorer\Advanced" "ListviewAlphaSelect" 0
    Set-RegValue "$User\Explorer\Advanced" "ListviewShadow" 0
    Set-RegValue "$User\Explorer\Advanced" "IconsOnly" 1              # 미리보기 사진 대신 아이콘
    Set-RegValue "HKCU:\Software\Microsoft\Windows\DWM" "EnableAeroPeek" 0
    Set-RegValue "HKCU:\Software\Microsoft\Windows\DWM" "AlwaysHibernateThumbnails" 0
}

Invoke-Step "클라우드 콘텐츠 검색 끄기" {
    Set-RegValue "$User\SearchSettings" "IsMSACloudSearchEnabled" 0
    Set-RegValue "$User\SearchSettings" "IsAADCloudSearchEnabled" 0
}

Invoke-Step "음성, 타이핑, 필기 개인 설정과 언어 목록 제공 끄기" {
    $Microsoft = "HKCU:\Software\Microsoft"
    Set-RegValue "$Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy" "HasAccepted" 0
    Set-RegValue "$Microsoft\Personalization\Settings" "AcceptedPrivacyPolicy" 0
    Set-RegValue "$Microsoft\InputPersonalization" "RestrictImplicitInkCollection" 1
    Set-RegValue "$Microsoft\InputPersonalization" "RestrictImplicitTextCollection" 1
    Set-RegValue "$Microsoft\InputPersonalization\TrainedDataStore" "HarvestContacts" 0
    Set-RegValue "$Microsoft\Input\TIPC" "Enabled" 0
    Set-RegValue "HKCU:\Control Panel\International\User Profile" "HttpAcceptLanguageOptOut" 1
}

Invoke-Step "배달 최적화 P2P 끄기, 저장소 센스 켜기" {
    Set-RegValue "$Policies\Windows\DeliveryOptimization" "DODownloadMode" 0
    Set-RegValue "$User\StorageSense\Parameters\StoragePolicy" "01" 1
}

if ($script:Changes.Count -gt 0) {
    $LogPath = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "optimize-windows-$(Get-Date -Format 'yyyyMMdd-HHmmss').csv"
    $script:Changes | Export-Csv -LiteralPath $LogPath -NoTypeInformation -Encoding UTF8
    Write-Host "`n변경 전 값 기록: $LogPath"
}

if ($script:Failed.Count -gt 0) {
    Write-Host "`n실패한 단계: $($script:Failed -join ', ')" -ForegroundColor Red
    exit 1
}
if ($Preview) { Write-Host "`n미리보기 완료. 변경한 항목은 없습니다." -ForegroundColor Green }
else { Write-Host "`n완료. PC를 재부팅하면 모두 반영됩니다." -ForegroundColor Green }
