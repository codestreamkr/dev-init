$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot

function Import-Functions([string]$Path) {
    $Tokens = $null
    $Errors = $null
    $Ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$Tokens, [ref]$Errors)
    if ($Errors.Count) { throw ($Errors | Out-String) }
    $Functions = $Ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)
    return [scriptblock]::Create(($Functions.Extent.Text -join "`n"))
}

. (Import-Functions (Join-Path $Root "boot.ps1"))
function Test-Windows { }
function Get-GitCommand { return $null }
function Ensure-Git { throw "Dry-run must not require Git." }
$DryRun = $true
$RepositoryUrl = "example"
$TargetDir = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$SkipAiInit = $true
$Output = (Main 6>&1 | Out-String -Width 500)
if ($Output -notlike "*install.ps1 -DryRun -SkipAiInit*") { throw "Dry-run must show the forwarded options." }
$SkipAiInit = $false

$DryRun = $false
function Test-GitFailure { $global:LASTEXITCODE = 128 }
$Failed = $false
try { Invoke-RepositoryInstall -Git "Test-GitFailure" }
catch { $Failed = $_.Exception.Message -like "git clone failed*" }
if (-not $Failed) { throw "Clone failure was not propagated." }

. (Import-Functions (Join-Path $Root "scripts/windows/bootstrap.ps1"))
# Package lifecycle tests use mock commands; no software is installed.
$script:AiInitRequired = $false
$script:CommandFound = $false
function Test-CommandAvailable { return $script:CommandFound }
$DryRun = $false
$script:Installed = $false
$script:CommandExitCode = 0
$script:Calls = @()
$script:ToolboxInstalled = $false
function Test-WingetPackageInstalled {
    param([string]$PackageId, [switch]$Partial)
    if ($Partial) { return $script:ToolboxInstalled }
    return $script:Installed
}
function Invoke-WingetCommand {
    param([string[]]$Arguments, [switch]$AllowFailure)
    $script:Calls += ,$Arguments
    return $script:CommandExitCode
}
function Assert-Equal($Actual, $Expected, [string]$Message) {
    if ($Actual -ne $Expected) { throw "$Message - expected $Expected, got $Actual" }
}
$Result = Invoke-WingetInstall -PackageId Example.App
Assert-Equal $Result.Status Installed "Missing package"
Assert-Equal $script:Calls[-1][0] install "Missing package command"

$script:CommandExitCode = 1
Assert-Equal (Invoke-WingetInstall Example.App).Status Failed "Install failure"
$script:CommandExitCode = 0

$script:Installed = $true
$Before = $script:Calls.Count
Assert-Equal (Invoke-WingetInstall Example.App).Status Skipped "Installed package"
Assert-Equal $script:Calls.Count $Before "Installed package command count"
$script:Installed = $false

# Programs installed outside winget are found by command, and only when one is mapped.
$script:CommandFound = $true
foreach ($Id in @('GitHub.cli', 'OpenJS.NodeJS.LTS', 'OpenAI.Codex')) {
    $Before = $script:Calls.Count
    Assert-Equal (Invoke-WingetInstall $Id).Status Skipped "Command lookup for $Id"
    Assert-Equal $script:Calls.Count $Before "Command lookup command count for $Id"
}
foreach ($Id in @('Python.Python.3.14', 'Microsoft.OpenJDK.21')) {
    Assert-Equal (Invoke-WingetInstall $Id).Status Installed "No command lookup for $Id"
}
$script:CommandFound = $false

# IDEs installed by JetBrains Toolbox are found without their shell scripts.
foreach ($Id in @('JetBrains.IntelliJIDEA.Ultimate', 'JetBrains.DataGrip')) {
    $script:ToolboxInstalled = $true
    Assert-Equal (Invoke-WingetInstall $Id).Status Skipped "Toolbox lookup for $Id"
    $script:ToolboxInstalled = $false
    Assert-Equal (Invoke-WingetInstall $Id).Status Installed "Missing IDE $Id"
}
Assert-Equal $script:AiInitRequired $false "Other packages do not require links"
Assert-Equal (Invoke-WingetInstall OpenAI.Codex).Status Installed "Missing Codex"
Assert-Equal $script:AiInitRequired $true "New Codex requires links"
$script:AiInitRequired = $false

$DryRun = $true
$Before = $script:Calls.Count
Assert-Equal (Invoke-WingetInstall Example.App).Status DryRun "Dry-run"
Assert-Equal $script:Calls.Count $Before "Dry-run command count"
$DryRun = $false

# A failure must not stop later package operations, but must fail the batch.
$script:Checked = @()
function Test-WingetPackageInstalled {
    param([string]$PackageId)
    $script:Checked += $PackageId
    if ($PackageId -eq 'Broken.App') { throw "Source unavailable" }
    return $false
}
$Failed = $false
try { Invoke-WingetPackageInstall @('Broken.App', 'Good.App') }
catch { $Failed = $true }
if (-not $Failed -or $script:Checked -notcontains 'Good.App') { throw "Batch failure handling failed." }

# Restore actual functions and test lookup exit codes through a mock executable.
. (Import-Functions (Join-Path $Root "scripts/windows/bootstrap.ps1"))
function Get-WingetCommand { return 'Test-WingetLookup' }
$script:LookupCode = 0
function Test-WingetLookup {
    $script:LookupArguments = $args
    $global:LASTEXITCODE = $script:LookupCode
    'Example App Example.App 1.0'
}
Assert-Equal (Test-WingetPackageInstalled Example.App) $true "Installed lookup"
if ($script:LookupArguments -notcontains '--exact') { throw "Package IDs must match exactly." }
Assert-Equal (Test-WingetPackageInstalled 'JetBrains Toolbox (IDEA-U)' -Partial) $true "Partial lookup"
if ($script:LookupArguments -contains '--exact') { throw "Partial IDs must not match exactly." }
$script:LookupCode = -1978335212
Assert-Equal (Test-WingetPackageInstalled Example.App) $false "Missing lookup"
Assert-Equal (Test-WingetPackageInstalled 'JetBrains Toolbox (IDEA-U)' -Partial) $false "Missing partial lookup"
$script:LookupCode = 1
$Failed = $false
try { Test-WingetPackageInstalled Example.App }
catch { $Failed = $true }
if (-not $Failed) { throw "Lookup errors must not be treated as missing packages." }

# Exercise the real PATH update against a temporary registry key, never the user environment.
$TestKey = "Software\dev-init-test-" + [guid]::NewGuid()
$Code = (Import-Functions (Join-Path $Root "scripts/windows/bootstrap.ps1")).ToString()
$TestCode = $Code.Replace('CreateSubKey("Environment")', "CreateSubKey(`"$TestKey`")")
if ($TestCode -eq $Code) { throw "The registry key of Add-UserPath was not redirected." }
. ([scriptblock]::Create($TestCode))
function Get-TestPath {
    (Get-Item "HKCU:\$TestKey").GetValue("Path", $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
}
try {
    Add-UserPath 'C:\first'
    Assert-Equal (Get-TestPath) 'C:\first' "Missing user PATH"
    Set-ItemProperty "HKCU:\$TestKey" -Name Path -Type ExpandString -Value '%USERPROFILE%\a;C:\b\'
    Add-UserPath (Join-Path $env:USERPROFILE 'a')
    Add-UserPath 'C:\b'
    Assert-Equal (Get-TestPath) '%USERPROFILE%\a;C:\b\' "Existing entries must not be added again"
    Add-UserPath 'C:\c'
    Assert-Equal (Get-TestPath) '%USERPROFILE%\a;C:\b\;C:\c' "Existing entries must be preserved"
    Assert-Equal (Get-Item "HKCU:\$TestKey").GetValueKind("Path") ExpandString "User PATH value type"
}
finally {
    if (Test-Path "HKCU:\$TestKey") { Remove-Item "HKCU:\$TestKey" }
}

# An existing Claude is left alone; a new one is verified, added to PATH, and linked.
function Test-CommandAvailable { return $script:ClaudeInstalled }
function Add-UserPath { param($Directory) $script:UserPaths += $Directory }
function Invoke-RestMethod {
    param($Uri)
    Assert-Equal $Uri 'https://claude.ai/install.ps1' "Claude installer URL"
    $script:ClaudeDownloads++
    return $script:ClaudeInstaller
}
function claude { throw "An existing Claude must not be called." }
$script:ClaudeDownloads = 0
$script:UserPaths = @()
$script:AiInitRequired = $false
$script:ClaudeInstaller = '$script:ClaudeInstalled = $true'

$script:ClaudeInstalled = $true
Install-ClaudeCli
Assert-Equal $script:ClaudeDownloads 0 "Existing Claude"
$script:ClaudeInstalled = $false
$DryRun = $true
Install-ClaudeCli
Assert-Equal $script:ClaudeDownloads 0 "Claude dry-run"
$DryRun = $false
Install-ClaudeCli
Assert-Equal $script:ClaudeDownloads 1 "Missing Claude download"
Assert-Equal $script:AiInitRequired $true "New Claude requires links"
Assert-Equal ($script:UserPaths -join '|') (Join-Path $env:USERPROFILE '.local\bin') "Claude user PATH"

foreach ($Installer in @('throw "Mock installer failure"', '# Installs nothing')) {
    $script:ClaudeInstaller = $Installer
    $script:ClaudeInstalled = $false
    $script:AiInitRequired = $false
    $script:UserPaths = @()
    $Failed = $false
    try { Install-ClaudeCli }
    catch { $Failed = $true }
    if (-not $Failed) { throw "Claude installation failure must propagate." }
    Assert-Equal $script:AiInitRequired $false "Failed Claude must not require links"
    Assert-Equal $script:UserPaths.Count 0 "Failed Claude must not change PATH"
}

$OriginalLocalAppData = $env:LOCALAPPDATA
$TestDirectory = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$env:LOCALAPPDATA = $TestDirectory
$DryRun = $false
$script:Runs = 0
$script:AiInitRequired = $false
function Test-CommandAvailable { return $true }
function Invoke-GitClone { }
function Invoke-PowerShellScript { $script:Runs++ }
try {
    Invoke-AiInitRepository -CommandName codex -Repository example -Destination unused
    Invoke-AiInitRepository -CommandName codex -Repository example -Destination unused
    if ($script:Runs -ne 1) { throw "Initialization must run once even when CLI exists." }

    # Old per-CLI markers must not prevent the shared initialization.
    New-Item -ItemType File -Path (Join-Path $TestDirectory "dev-init/claude.initialized") | Out-Null
    $Before = $script:Runs
    Invoke-AiInit
    Invoke-AiInit
    Assert-Equal $script:Runs ($Before + 1) "Shared initialization must run once despite old markers"
    $Before = $script:Runs
    $script:AiInitRequired = $true
    Invoke-AiInit
    Assert-Equal $script:Runs ($Before + 1) "New CLI must refresh links despite the shared marker"
    $script:AiInitRequired = $false
    Remove-Item (Join-Path $TestDirectory "dev-init/claude.initialized")

    function Invoke-PowerShellScript { throw "Install failed" }
    $Failed = $false
    try { Invoke-AiInitRepository -CommandName claude -Repository example -Destination unused }
    catch { $Failed = $true }
    if (-not $Failed) { throw "Initialization failure was not propagated." }
    if (Test-Path (Join-Path $TestDirectory "dev-init/claude.initialized")) {
        throw "Failed initialization must not create a marker."
    }
    Write-Host "Windows regression checks passed."
}
finally {
    $env:LOCALAPPDATA = $OriginalLocalAppData
    if (Test-Path $TestDirectory) { Remove-Item -Recurse -Force $TestDirectory }
}

# Check the entrypoint routes to the shared repository once and honors SkipAiInit.
$script:Routes = @()
function Invoke-AiInitRepository {
    param($CommandName, $Repository, $Destination)
    $script:Routes += [pscustomobject]@{ Name = $CommandName; Repository = $Repository; Destination = $Destination }
}
$SkipAiInit = $false
Invoke-AiInit
$SkipAiInit = $true
Invoke-AiInit
Assert-Equal $script:Routes.Count 1 "AI entrypoint invocation count"
Assert-Equal $script:Routes[0].Name 'ai-comm-init' "AI marker identity"
Assert-Equal $script:Routes[0].Repository 'https://github.com/codestreamkr/ai-comm-init.git' "AI repository"
Assert-Equal $script:Routes[0].Destination (Join-Path $env:TEMP 'ai-comm-init') "AI destination"
Write-Host "Shared AI entrypoint checks passed."

# Native AI CLI lifecycle tests use functions instead of installed applications.
. (Import-Functions (Join-Path $Root "scripts/windows/bootstrap.ps1"))
$DryRun = $false
$script:AiInitRequired = $false
$script:CliInstalled = $true
$script:Downloads = 0
function Test-CommandAvailable { return $script:CliInstalled }
function agy { throw "An existing agy must not be called." }
function grok { throw "An existing grok must not be called." }

function Invoke-RestMethod {
    param($Uri)
    Assert-Equal $Uri 'https://example.invalid/install.ps1' "Native installer URL"
    $script:Downloads++
    return '# Mock installer'
}
function Invoke-PowerShellScript {
    param($ScriptPath)
    if (-not (Test-Path $ScriptPath)) { throw "Installer must be saved before execution." }
    $script:CliInstalled = $true
}
foreach ($Name in @('agy', 'grok')) {
    $script:CliInstalled = $true
    $Before = $script:Downloads
    Install-NativeAiCli -CommandName $Name -InstallerUrl 'https://example.invalid/install.ps1'
    Assert-Equal $script:Downloads $Before "Existing native CLI"
    $script:CliInstalled = $false
    $script:AiInitRequired = $false
    $Before = $script:Downloads
    $DryRun = $true
    Install-NativeAiCli -CommandName $Name -InstallerUrl 'https://example.invalid/install.ps1'
    Assert-Equal $script:Downloads $Before "Missing native CLI dry-run"
    $DryRun = $false
    Install-NativeAiCli -CommandName $Name -InstallerUrl 'https://example.invalid/install.ps1'
    Assert-Equal $script:Downloads ($Before + 1) "Missing native CLI download"
    Assert-Equal $script:AiInitRequired $true "New native CLI requires links"
}

$script:InstallerPath = $null
function Invoke-PowerShellScript {
    param($ScriptPath)
    $script:InstallerPath = $ScriptPath
    throw "Mock installer failure"
}
$script:CliInstalled = $false
$script:AiInitRequired = $false
$Failed = $false
try { Install-NativeAiCli -CommandName agy -InstallerUrl 'https://example.invalid/install.ps1' }
catch { $Failed = $true }
if (-not $Failed) { throw "Native installer failure must propagate." }
if (-not $script:InstallerPath -or (Test-Path $script:InstallerPath)) {
    throw "Failed native installation must remove its temporary installer."
}
Assert-Equal $script:AiInitRequired $false "Failed installation must not mark links for refresh"

$OriginalAppData = $env:APPDATA
if (-not $env:APPDATA) { $env:APPDATA = $env:TEMP }
$script:NpmCalls = @()
$script:UserPaths = @()
function Add-UserPath { param($Directory) $script:UserPaths += $Directory }
$script:NpmExit = 0
function npm.cmd {
    $script:NpmCalls += ,$args
    $script:CliInstalled = $true
    $global:LASTEXITCODE = $script:NpmExit
}
try {
    $script:CliInstalled = $false
    $script:AiInitRequired = $false
    Install-PiCli
    Assert-Equal $script:AiInitRequired $true "New Pi requires links"
    $ExpectedPrefix = Join-Path $env:APPDATA 'npm'
    Assert-Equal ($script:NpmCalls[-1] -join '|') "install|--global|--prefix|$ExpectedPrefix|--ignore-scripts|@earendil-works/pi-coding-agent@latest" "Pi npm arguments"
    Assert-Equal ($script:UserPaths -join '|') $ExpectedPrefix "Pi user PATH"
    $Before = $script:NpmCalls.Count
    Install-PiCli
    Assert-Equal $script:NpmCalls.Count $Before "Existing Pi"
    $script:CliInstalled = $false
    $DryRun = $true
    Install-PiCli
    Assert-Equal $script:NpmCalls.Count $Before "Pi dry-run"
    $DryRun = $false
    $script:NpmExit = 7
    $Failed = $false
    try { Install-PiCli }
    catch { $Failed = $true }
    if (-not $Failed) { throw "Pi npm failure must propagate." }
}
finally { $env:APPDATA = $OriginalAppData }
Write-Host "Additional AI CLI regression checks passed."

# A failed step must not stop later steps, but the run must still fail.
$script:Steps = @()
$script:FailedSteps = @()
$OriginalPath = $env:PATH
function Test-Windows { }
function Test-Winget { }
function Get-WingetPackages { return 'Example.App' }
function Invoke-WingetPackageInstall { $script:Steps += 'winget'; if ($script:BreakWinget) { throw "Mock package failure" } }
function Install-ClaudeCli { $script:Steps += 'claude' }
function Install-NativeAiCli { param($CommandName, $InstallerUrl) $script:Steps += $CommandName }
function Install-PiCli {
    $script:Steps += 'pi'
    if (($env:PATH -split ';') -notcontains "$env:APPDATA\npm") { throw "Pi lookup needs the npm prefix in PATH." }
}
function Invoke-AiInit { $script:Steps += 'init' }
try {
    $script:BreakWinget = $true
    $Message = ''
    try { Main }
    catch { $Message = $_.Exception.Message }
    Assert-Equal ($script:Steps -join '|') 'winget|claude|agy|grok|pi|init' "Steps after a failure"
    if ($Message -notlike '1 setup step(s) failed*') { throw "A failed step must fail the run." }

    $script:BreakWinget = $false
    $script:FailedSteps = @()
    Main
}
finally { $env:PATH = $OriginalPath }
Write-Host "Setup step checks passed."

# GitHub Actions exits with the last native exit code, which the mocks above changed.
$global:LASTEXITCODE = 0
