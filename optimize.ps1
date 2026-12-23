# Keep this file ASCII without a BOM so that "irm <url> | iex" can parse it.
[CmdletBinding()]
param(
    [switch]$Preview,
    [switch]$KeepWidgets,
    [switch]$KeepOneDrive,
    [switch]$Yes
)

function Invoke-Optimize {
    param([string[]]$Options)

    $ErrorActionPreference = "Stop"
    $Script = $null

    # Use the local copy when this file runs from a cloned repository.
    if ($PSScriptRoot) { $Script = Join-Path $PSScriptRoot "scripts\windows\optimize.ps1" }

    if (-not $Script -or -not (Test-Path -LiteralPath $Script)) {
        $Url = "https://raw.githubusercontent.com/codestreamkr/dev-init/refs/heads/main/scripts/windows/optimize.ps1"
        $Script = Join-Path $env:TEMP "dev-init-optimize.ps1"
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $Url -OutFile $Script -UseBasicParsing
    }

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script @Options
}

$Options = @()
if ($Preview) { $Options += "-Preview" }
if ($KeepWidgets) { $Options += "-KeepWidgets" }
if ($KeepOneDrive) { $Options += "-KeepOneDrive" }
if ($Yes) { $Options += "-Yes" }

Invoke-Optimize -Options $Options
