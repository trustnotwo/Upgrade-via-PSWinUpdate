# Windows Upgrade via PSWindowsUpdate 
# Version 2.3
# 09/30/2025

# Cleaning up old logs
New-Item 'C:\temp' -ItemType Directory -Force | Out-Null
if (Test-Path "C:\temp\WinUpgrade2.log"){
    Remove-Item "C:\temp\WinUpgrade2.log"
}

$global:ExitCode = 0  

# Timestamp for logging
function Write-Log {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO','WARN','ERROR')] [string]$Level = 'INFO'
    )
    $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    Write-Output "[$timestamp] [$Level] $Message"
}


# Starting Logging
$LogFile = "C:\temp\WinUpgrade2.log"
Start-Transcript -Path $LogFile -Append
Write-Log "Starting Logging "
Write-Log "Computer name: $env:COMPUTERNAME"
$ErrorActionPreference = 'Stop'

try {
    # Installing Dependencies
    if (-not (Get-PackageProvider -Name NuGet -ListAvailable -ErrorAction SilentlyContinue)) {
        Install-PackageProvider -Name NuGet -Force -Scope AllUsers -Confirm:$false
        Write-Log "Installing NuGet"
    }

    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted

    Write-Log "Installing PSWindowsUpdate"
    Install-Module -Name PSWindowsUpdate -Force -Scope AllUsers -Confirm:$false -ErrorAction Stop
    Import-Module PSWindowsUpdate -Force

    try { Add-WUServiceManager -MicrosoftUpdate -Confirm:$false -ErrorAction SilentlyContinue | Out-Null } catch {}

    # Searching for available Windows 10 Cumulative updates that may prevent 11 install
    Write-Log "Checking for Windows 10 cumulative updates before searching for upgrades..."
    $cuUpdates = Get-WindowsUpdate -MicrosoftUpdate -Category "Updates" | Where-Object { $_.Title -match "Cumulative Update for Windows 10" -and -not $_.IsInstalled} 

    if ($cuUpdates) {
        $cuName = $cuUpdates.title
        Write-Log "Windows 10 Cumulative updates were missing. The script will attempt to install these now. You may need to run this script again after a full reboot." -Level WARN
        Write-Log "Missing $cuName"
        Write-Log "Installing cumulative updates..."
        $cuUpdates | Install-WindowsUpdate -AcceptAll -IgnoreReboot -Verbose -Confirm:$false
    } else {
        Write-Log "No cumulative updates found."
    }

    # Searching for Windows Upgrades
    Write-Log "Searching for Windows Upgrades"
    $winUpgrades = Get-WindowsUpdate -WindowsUpdate -Category "Upgrades" -Download -Verbose -Confirm:$false |
        Where-Object {
            (-not $_.IsInstalled) -and (
                $_.Title -like "Feature update to Windows*" -or
                $_.Title -like "*Windows 11*"
            )
        }

    # Installing Windows Upgrades if they are present
    if ($winUpgrades){
        $upgradeTitle = $winUpgrades.title
        Write-Log "Found $upgradeTitle, installing now..."
        $winUpgrades | Install-WindowsUpdate -AcceptAll -IgnoreReboot -Verbose -Confirm:$false
    } else {
        Write-Log "No Windows Upgrades have been found. If you just installed other updates you may need to reboot and try again."
    }

    # Prompting for reboot if necessary, reboots if no users are signed in, exits script if no reboot is required
    $status = Get-WURebootStatus
    if ($status.IsRebootRequired) {
        $global:ExitCode = 3010
        $users = (quser 2>$null | Select-String "Active|Disc").Count
        if ($users -gt 0) {
            Write-Log "A reboot is required, but users are signed in. Sending notification..."
            msg * /time:60 "The Windows upgrade has been completed and a reboot is required. It may take some time for the update to complete once your computer is restarted."
        } else {
            Write-Log "A reboot is required, no users are signed in. Rebooting in 30 seconds..."
            shutdown.exe /r /t 30 /c "Windows upgrade complete: reboot required to finish installation."
        }
    }
    else {
        Write-Log "No reboot required."
    }

} 
catch {
    Write-Log "$($_.Exception.Message)" -Level ERROR
    $global:ExitCode = 1  
} 

finally {
    Stop-Transcript
    $host.SetShouldExit($global:ExitCode)
    exit $global:ExitCode
}
