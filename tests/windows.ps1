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
$Output = (Main 6>&1 | Out-String -Width 500)
if ($Output -notlike "*install.ps1 -DryRun*") { throw "Dry-run must show the forwarded options." }

$DryRun = $false
function Test-GitFailure { $global:LASTEXITCODE = 128 }
$Failed = $false
try { Invoke-RepositoryInstall -Git "Test-GitFailure" }
catch { $Failed = $_.Exception.Message -like "git clone failed*" }
if (-not $Failed) { throw "Clone failure was not propagated." }

. (Import-Functions (Join-Path $Root "scripts/windows/bootstrap.ps1"))
# Package lifecycle tests use mock commands; no software is installed.
$script:CommandFound = $false
function Test-CommandAvailable { return $script:CommandFound }
$DryRun = $false
$script:Installed = $false
$script:CommandExitCode = 0
$script:Calls = @()
function Test-WingetPackageInstalled {
    param([string]$PackageId)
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
if (($script:Calls[-1] -join ' ') -notlike '*--scope machine*') { throw "Packages must install for all users by default." }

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
foreach ($Id in @('GitHub.cli', 'OpenJS.NodeJS.LTS')) {
    $Before = $script:Calls.Count
    Assert-Equal (Invoke-WingetInstall $Id).Status Skipped "Command lookup for $Id"
    Assert-Equal $script:Calls.Count $Before "Command lookup command count for $Id"
}
foreach ($Id in @('Python.Python.3.14', 'Microsoft.OpenJDK.21')) {
    Assert-Equal (Invoke-WingetInstall $Id).Status Installed "No command lookup for $Id"
}
$script:CommandFound = $false

$DryRun = $true
$Before = $script:Calls.Count
Assert-Equal (Invoke-WingetInstall Example.App).Status DryRun "Dry-run"
Assert-Equal $script:Calls.Count $Before "Dry-run command count"
$DryRun = $false

# The package list can pass extra winget options, including another scope.
Invoke-WingetPackageInstall @('Pinned.App --version 1.0 --installer-type wix', 'Example.App', 'User.App --scope user')
if (($script:Calls[-3] -join ' ') -notlike '*Pinned.App --exact --scope machine --version 1.0 --installer-type wix --silent*') { throw "Listed options must be passed to winget." }
if (($script:Calls[-2] -join ' ') -notlike '*Example.App*--scope machine*') { throw "Listed packages must default to machine scope." }
if (($script:Calls[-1] -join ' ') -notlike '*User.App --exact --scope user --silent*') { throw "A listed scope must replace the default." }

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
$script:LookupCode = -1978335212
Assert-Equal (Test-WingetPackageInstalled Example.App) $false "Missing lookup"
$script:LookupCode = 1
$Failed = $false
try { Test-WingetPackageInstalled Example.App }
catch { $Failed = $true }
if (-not $Failed) { throw "Lookup errors must not be treated as missing packages." }

# A package failure must fail the whole run.
function Test-Windows { }
function Test-Winget { }
function Get-WingetPackages { return 'Example.App' }
function Invoke-WingetPackageInstall { if ($script:BreakWinget) { throw "Mock package failure" } }
$script:BreakWinget = $true
$Failed = $false
try { Main }
catch { $Failed = $true }
if (-not $Failed) { throw "A package failure must fail the run." }
$script:BreakWinget = $false
Main
Write-Host "Windows regression checks passed."

# GitHub Actions exits with the last native exit code, which the mocks above changed.
$global:LASTEXITCODE = 0
