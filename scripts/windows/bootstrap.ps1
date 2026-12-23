[CmdletBinding()]
param(
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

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
        [string]$PackageId
    )

    $Winget = Get-WingetCommand
    $Arguments = @(
        "list",
        "--id",
        $PackageId,
        "--exact",
        "--accept-source-agreements"
    )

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
    }
}

function Invoke-WingetInstall {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,

        [string[]]$Options = @()
    )

    if ($Options -notcontains "--scope") { $Options = @("--scope", "machine") + $Options }

    $CommandName = Get-PackageCommand -PackageId $PackageId

    if ($DryRun) {
        Write-Host "[dry-run] winget list --id $PackageId --exact"
        if ($CommandName) {
            Write-Host "[dry-run] If not listed: check command $CommandName"
        }
        Write-Host "[dry-run] If missing: winget install --id $PackageId --exact $($Options -join ' ') --silent"
        return [pscustomobject]@{ PackageId = $PackageId; Status = "DryRun"; ExitCode = 0 }
    }

    if ((Test-WingetPackageInstalled -PackageId $PackageId) -or
        ($CommandName -and (Test-CommandAvailable -Name $CommandName))) {
        Write-Host "Already installed: $PackageId"
        return [pscustomobject]@{ PackageId = $PackageId; Status = "Skipped"; ExitCode = 0 }
    }

    $Arguments = @("install", "--id", $PackageId, "--exact") + $Options + @(
        "--silent", "--accept-package-agreements", "--accept-source-agreements"
    )
    $ExitCode = Invoke-WingetCommand -AllowFailure -Arguments $Arguments

    $Status = "Failed"
    if ($ExitCode -eq 0) {
        $Status = "Installed"
    }
    return [pscustomobject]@{ PackageId = $PackageId; Status = $Status; ExitCode = $ExitCode }
}

function Invoke-WingetPackageInstall {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Packages
    )

    $Results = foreach ($Line in $Packages) {
        # "<package id> [winget install options]"
        $Package, $Options = $Line -split "\s+"

        try {
            Invoke-WingetInstall -PackageId $Package -Options @($Options | Where-Object { $_ })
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

function Main {
    Test-Windows
    Test-Winget

    $Packages = Get-WingetPackages

    Invoke-WingetPackageInstall -Packages $Packages
}

Main
