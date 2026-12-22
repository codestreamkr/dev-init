[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$SkipAiInit
)

$ErrorActionPreference = "Stop"
$script:AiInitRequired = $false
$script:FailedSteps = @()

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Resolve-Path (Join-Path $ScriptDir "..\..")
$PackageFile = Join-Path $RootDir "config\winget\packages.txt"

function Test-Windows {
    if ([Environment]::OSVersion.Platform -ne "Win32NT") {
        throw "This script must run on Windows."
    }
}

function Test-Winget {
    [void](Get-WingetCommand)
}

function Get-WingetCommand {
    $WingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue

    if (-not $WingetCommand) {
        $WingetCommand = Get-Command winget -ErrorAction SilentlyContinue
    }

    if (-not $WingetCommand) {
        throw "winget is not installed. Install App Installer from Microsoft Store first."
    }

    return $WingetCommand.Source
}

function Invoke-WingetCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,

        [switch]$AllowFailure
    )

    $Winget = Get-WingetCommand

    Write-Host "Running: $Winget $($Arguments -join ' ')"
    & $Winget @Arguments | ForEach-Object { Write-Host $_ }
    $ExitCode = $LASTEXITCODE

    if ($ExitCode -ne 0 -and -not $AllowFailure) {
        throw "winget failed with exit code ${ExitCode}: $($Arguments -join ' ')"
    }

    return $ExitCode
}

function Get-GitCommand {
    $GitCommand = Get-Command git -ErrorAction SilentlyContinue

    if ($GitCommand) {
        return $GitCommand.Source
    }

    $Candidates = @(
        "$env:ProgramFiles\Git\cmd\git.exe",
        "$env:ProgramFiles\Git\bin\git.exe",
        "${env:ProgramFiles(x86)}\Git\cmd\git.exe",
        "${env:ProgramFiles(x86)}\Git\bin\git.exe"
    )

    foreach ($Candidate in $Candidates) {
        if ($Candidate -and (Test-Path $Candidate)) {
            return $Candidate
        }
    }

    throw "git is not available. Reopen PowerShell after Git installation and run this script again."
}

function Get-WingetPackages {
    if (-not (Test-Path $PackageFile)) {
        throw "Package file not found: $PackageFile"
    }

    Get-Content $PackageFile |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith("#") }
}

function Test-WingetPackageInstalled {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,

        [switch]$Partial
    )

    $Winget = Get-WingetCommand
    $Arguments = @(
        "list",
        "--id",
        $PackageId,
        "--accept-source-agreements"
    )
    if (-not $Partial) { $Arguments += "--exact" }

    Write-Host "Checking installed package: $PackageId"
    $Output = & $Winget @Arguments 2>&1
    $ExitCode = $LASTEXITCODE

    if ($ExitCode -ne 0) {
        # APPINSTALLER_CLI_ERROR_NO_APPLICATIONS_FOUND (signed or unsigned HRESULT).
        if (($ExitCode -band 0xffffffffL) -eq 0x8A150014L) {
            return $false
        }
        throw "winget list failed with exit code ${ExitCode}: $PackageId"
    }

    # Partial IDs may be truncated in the output, so rely on the winget filter.
    if ($Partial) { return $true }

    $PackagePattern = "(^|\s)$([regex]::Escape($PackageId))(\s|$)"
    return [bool]($Output | Where-Object { $_ -match $PackagePattern })
}

function Get-PackageCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId
    )

    # Commands that reveal installations made outside winget, such as npm.
    switch ($PackageId) {
        "GitHub.cli" { return "gh" }
        "OpenJS.NodeJS.LTS" { return "node" }
        "OpenAI.Codex" { return "codex" }
    }
}

function Get-ToolboxAppId {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId
    )

    # winget lists IDEs installed by JetBrains Toolbox under these IDs, followed by a GUID.
    switch ($PackageId) {
        "JetBrains.IntelliJIDEA.Ultimate" { return "JetBrains Toolbox (IDEA-U)" }
        "JetBrains.DataGrip" { return "JetBrains Toolbox (datagrip)" }
    }
}

function Invoke-WingetInstall {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId
    )

    $CommandName = Get-PackageCommand -PackageId $PackageId
    $ToolboxAppId = Get-ToolboxAppId -PackageId $PackageId

    if ($DryRun) {
        Write-Host "[dry-run] winget list --id $PackageId --exact"
        if ($CommandName) {
            Write-Host "[dry-run] If not listed: check command $CommandName"
        }
        if ($ToolboxAppId) {
            Write-Host "[dry-run] If not listed: winget list --id `"$ToolboxAppId`""
        }
        Write-Host "[dry-run] If missing: winget install --id $PackageId --exact --silent"
        return [pscustomobject]@{ PackageId = $PackageId; Status = "DryRun"; ExitCode = 0 }
    }

    if ((Test-WingetPackageInstalled -PackageId $PackageId) -or
        ($CommandName -and (Test-CommandAvailable -Name $CommandName)) -or
        ($ToolboxAppId -and (Test-WingetPackageInstalled -PackageId $ToolboxAppId -Partial))) {
        Write-Host "Already installed: $PackageId"
        return [pscustomobject]@{ PackageId = $PackageId; Status = "Skipped"; ExitCode = 0 }
    }

    $ExitCode = Invoke-WingetCommand -AllowFailure -Arguments @(
        "install", "--id", $PackageId, "--exact", "--silent",
        "--accept-package-agreements", "--accept-source-agreements"
    )

    $Status = "Failed"
    if ($ExitCode -eq 0) {
        $Status = "Installed"
        if ($PackageId -eq "OpenAI.Codex") { $script:AiInitRequired = $true }
    }
    return [pscustomobject]@{ PackageId = $PackageId; Status = $Status; ExitCode = $ExitCode }
}

function Invoke-WingetPackageInstall {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Packages
    )

    $Results = foreach ($Package in $Packages) {
        try {
            Invoke-WingetInstall -PackageId $Package
        }
        catch {
            Write-Host "Package operation failed: $Package - $($_.Exception.Message)"
            [pscustomobject]@{ PackageId = $Package; Status = "Failed"; ExitCode = -1 }
        }
    }

    $Failed = @($Results | Where-Object { $_.Status -eq "Failed" })

    if ($Failed.Count -eq 0) {
        Write-Host "Winget package installation completed."
        return
    }

    Write-Host "Winget package installation failed for $($Failed.Count) package(s)."

    foreach ($Item in $Failed) {
        Write-Host "- $($Item.PackageId): exit code $($Item.ExitCode)"
    }

    throw "Failed winget packages: $($Failed.PackageId -join ', ')"
}

function Test-CommandAvailable {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Add-UserPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory
    )

    # Read and write the raw value so entries such as %USERPROFILE% stay unexpanded.
    $Key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("Environment")
    try {
        $Current = [string]$Key.GetValue("Path", "", [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $Entries = @($Current -split ";" | Where-Object { $_ })
        $Expanded = @($Entries | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd("\") })
        if ($Expanded -contains $Directory.TrimEnd("\")) { return }

        $Key.SetValue("Path", (($Entries + $Directory) -join ";"), [Microsoft.Win32.RegistryValueKind]::ExpandString)
    }
    finally {
        $Key.Close()
    }

    # Removing an unused variable notifies running programs that the environment changed.
    [Environment]::SetEnvironmentVariable("DEV_INIT_PATH_REFRESH", $null, "User")
    Write-Host "Added to user PATH: $Directory"
}

function Install-ClaudeCli {
    if (Test-CommandAvailable -Name "claude") {
        Write-Host "Already installed: Claude CLI"
        return
    }

    if ($DryRun) {
        Write-Host "[dry-run] Download https://claude.ai/install.ps1 with certificate validation and run it."
        return
    }

    $PreviousSecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol
    try {
        [System.Net.ServicePointManager]::SecurityProtocol = $PreviousSecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
        $Installer = Invoke-RestMethod -Uri "https://claude.ai/install.ps1"
        Invoke-Expression $Installer
        if (-not (Test-CommandAvailable -Name "claude")) {
            throw "Claude CLI installation did not make claude available."
        }
        $script:AiInitRequired = $true
        Add-UserPath -Directory (Join-Path $env:USERPROFILE ".local\bin")
    }
    finally {
        [System.Net.ServicePointManager]::SecurityProtocol = $PreviousSecurityProtocol
    }
}

function Install-NativeAiCli {
    param(
        [Parameter(Mandatory = $true)][string]$CommandName,
        [Parameter(Mandatory = $true)][string]$InstallerUrl
    )

    if (Test-CommandAvailable -Name $CommandName) {
        Write-Host "Already installed: $CommandName"
        return
    }
    if ($DryRun) {
        Write-Host "[dry-run] Download $InstallerUrl and run the native installer."
        return
    }

    $InstallerPath = Join-Path $env:TEMP ("dev-init-" + [guid]::NewGuid() + ".ps1")
    $PreviousSecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol
    try {
        [System.Net.ServicePointManager]::SecurityProtocol = $PreviousSecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
        $Installer = Invoke-RestMethod -Uri $InstallerUrl
        Set-Content -LiteralPath $InstallerPath -Value $Installer -Encoding UTF8
        Invoke-PowerShellScript -ScriptPath $InstallerPath
        if (-not (Test-CommandAvailable -Name $CommandName)) {
            throw "$CommandName installation did not make the command available."
        }
        $script:AiInitRequired = $true
    }
    finally {
        [System.Net.ServicePointManager]::SecurityProtocol = $PreviousSecurityProtocol
        if (Test-Path -LiteralPath $InstallerPath) { Remove-Item -LiteralPath $InstallerPath }
    }
}

function Install-PiCli {
    if (Test-CommandAvailable -Name "pi") {
        Write-Host "Already installed: Pi CLI"
        return
    }
    $NpmPrefix = Join-Path $env:APPDATA "npm"
    if ($DryRun) {
        Write-Host "[dry-run] npm.cmd install --global --prefix $NpmPrefix --ignore-scripts @earendil-works/pi-coding-agent@latest"
        return
    }

    & npm.cmd install --global --prefix $NpmPrefix --ignore-scripts @earendil-works/pi-coding-agent@latest
    if ($LASTEXITCODE -ne 0) { throw "Pi CLI installation failed with exit code $LASTEXITCODE" }
    if (-not (Test-CommandAvailable -Name "pi")) { throw "Pi CLI installation did not make pi available." }
    $script:AiInitRequired = $true
    Add-UserPath -Directory $NpmPrefix
}

function Invoke-GitClone {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Repository,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    $Git = Get-GitCommand

    if (Test-Path $Destination) {
        Remove-Item -Recurse -Force $Destination
    }

    & $Git clone $Repository $Destination
    if ($LASTEXITCODE -ne 0) {
        throw "git clone failed with exit code ${LASTEXITCODE}: $Repository"
    }
}

function Invoke-PowerShellScript {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptPath
    )

    $PowerShell = Get-Command powershell.exe -ErrorAction SilentlyContinue

    if (-not $PowerShell) {
        throw "powershell.exe is not available."
    }

    $Arguments = @(
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        $ScriptPath
    )

    Write-Host "Running: $($PowerShell.Source) $($Arguments -join ' ')"
    & $PowerShell.Source @Arguments

    if ($LASTEXITCODE -ne 0) {
        throw "PowerShell script failed with exit code ${LASTEXITCODE}: $ScriptPath"
    }
}

function Invoke-AiInitRepository {
    param(
        [Parameter(Mandatory = $true)]
        [string]$CommandName,

        [Parameter(Mandatory = $true)]
        [string]$Repository,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    $StateDir = Join-Path $env:LOCALAPPDATA "dev-init"
    $Marker = Join-Path $StateDir "$CommandName.initialized"

    if ((Test-Path $Marker) -and -not $script:AiInitRequired) {
        Write-Host "Already initialized: $CommandName"
        return
    }

    if ($DryRun) {
        Write-Host "[dry-run] git clone $Repository $Destination"
        Write-Host "[dry-run] powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Destination\install.ps1"
        return
    }

    Invoke-GitClone -Repository $Repository -Destination $Destination
    Invoke-PowerShellScript -ScriptPath (Join-Path $Destination "install.ps1")
    New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
    New-Item -ItemType File -Force -Path $Marker | Out-Null
}

function Invoke-AiInit {
    if ($SkipAiInit) {
        return
    }

    $AiInitDir = Join-Path $env:TEMP "ai-comm-init"

    Invoke-AiInitRepository `
        -CommandName "ai-comm-init" `
        -Repository "https://github.com/codestreamkr/ai-comm-init.git" `
        -Destination $AiInitDir
}

function Invoke-Step {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][scriptblock]$Action
    )

    try {
        & $Action
    }
    catch {
        Write-Host "Step failed: $Name - $($_.Exception.Message)"
        $script:FailedSteps += "$Name - $($_.Exception.Message)"
    }
}

function Main {
    Test-Windows
    Test-Winget

    $Packages = Get-WingetPackages

    Invoke-Step "winget packages" { Invoke-WingetPackageInstall -Packages $Packages }

    # Refresh user and machine PATH after winget installs Node and other CLIs.
    if (-not $DryRun) {
        $env:PATH = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User") + ";" + $env:PATH
    }
    $env:PATH = "$env:LOCALAPPDATA\agy\bin;$env:USERPROFILE\.local\bin;$env:USERPROFILE\.grok\bin;$env:APPDATA\npm;$env:PATH"

    Invoke-Step "Claude CLI" { Install-ClaudeCli }
    Invoke-Step "agy" { Install-NativeAiCli -CommandName "agy" -InstallerUrl "https://antigravity.google/cli/install.ps1" }
    Invoke-Step "grok" { Install-NativeAiCli -CommandName "grok" -InstallerUrl "https://x.ai/cli/install.ps1" }
    Invoke-Step "Pi CLI" { Install-PiCli }
    Invoke-Step "AI initialization" { Invoke-AiInit }

    if ($script:FailedSteps.Count -gt 0) {
        Write-Host "Failed steps:"
        foreach ($Step in $script:FailedSteps) { Write-Host "- $Step" }
        throw "$($script:FailedSteps.Count) setup step(s) failed. Fix the cause and run this script again."
    }
}

Main
