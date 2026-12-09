#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Installs a CI-built 7ZipExplorerExtension.msix. Run it as admin from the
    folder you extracted the build artifact into.

    Trusts the build's public certificate (7ZipExplorerExtension.cer) in
    LocalMachine\TrustedPeople, replacing any earlier one with the same subject,
    then registers the package and restarts Explorer.
#>

$ErrorActionPreference = "Stop"
$Here = $PSScriptRoot
$Msix = Join-Path $Here "7ZipExplorerExtension.msix"
$CerPath = Join-Path $Here "7ZipExplorerExtension.cer"
$Subject = "CN=7ZipExplorerExtension"

# Explorer and a COM surrogate (dllhost.exe) keep 7ZipMenu.dll loaded, and
# Remove-AppxPackage waits for them forever. Close them first.
function Stop-ExtensionHosts {
    Get-Process dllhost -ErrorAction SilentlyContinue | Where-Object {
        try { $_.Modules.ModuleName -contains "7ZipMenu.dll" } catch { $false }
    } | ForEach-Object {
        Write-Host "Closing dllhost.exe ($($_.Id)) that has the extension loaded"
        Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
    }
    Write-Host "Stopping Explorer (it restarts at the end)..."
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
}

foreach ($p in $Msix, $CerPath) { if (-not (Test-Path $p)) { throw "Missing $p" } }

$sevenZip = (Get-ItemProperty "HKLM:\SOFTWARE\7-Zip" -ErrorAction SilentlyContinue)
if (-not $sevenZip -and -not (Test-Path "$env:ProgramFiles\7-Zip\7zG.exe")) {
    Write-Warning "7-Zip doesn't look installed. The menu needs it: https://www.7-zip.org/"
}

$newCert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($CerPath)
if ($newCert.Subject -ne $Subject) { throw "Unexpected certificate subject: $($newCert.Subject)" }


$store = New-Object System.Security.Cryptography.X509Certificates.X509Store("TrustedPeople", "LocalMachine")
$store.Open("ReadWrite")
try {
    foreach ($c in @($store.Certificates | Where-Object { $_.Subject -eq $Subject -and $_.Thumbprint -ne $newCert.Thumbprint })) {
        Write-Host "Removing old trusted certificate $($c.Thumbprint)"
        $store.Remove($c)
    }
    Write-Host "Trusting $($newCert.Thumbprint) in LocalMachine\TrustedPeople"
    $store.Add($newCert)
}
finally { $store.Close() }

Stop-ExtensionHosts
try {
    # Any other version installs over the old one in place (-ForceUpdateFromAnyVersion
    # covers going back to an older build). Only the same version must be removed first.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($Msix)
    try {
        $reader = New-Object System.IO.StreamReader($zip.GetEntry("AppxManifest.xml").Open())
        $newVersion = [version]([xml]$reader.ReadToEnd()).Package.Identity.Version
        $reader.Close()
    } finally { $zip.Dispose() }

    $existing = Get-AppxPackage -Name "7ZipExplorerExtension" -ErrorAction SilentlyContinue
    if ($existing -and [version]$existing.Version -eq $newVersion) {
        Write-Host "Removing installed version $($existing.Version)..."
        try { Remove-AppxPackage -Package $existing.PackageFullName }
        catch { Write-Warning "Couldn't remove $($existing.Version) ($($_.Exception.Message.Split([Environment]::NewLine)[0])). Installing anyway." }
        Start-Sleep -Seconds 2
    }
    Write-Host "Registering package..."
    Add-AppxPackage -Path $Msix -ForceApplicationShutdown -ForceUpdateFromAnyVersion
}
finally {
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) {
        Write-Host "Starting Explorer..."
        Start-Process explorer
    }
}

Write-Host "Done. Right-click a file to see 7-Zip in the menu."
