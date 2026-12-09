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

foreach ($p in $Msix, $CerPath) { if (-not (Test-Path $p)) { throw "Missing $p" } }

$sevenZip = (Get-ItemProperty "HKLM:\SOFTWARE\7-Zip" -ErrorAction SilentlyContinue)
if (-not $sevenZip -and -not (Test-Path "$env:ProgramFiles\7-Zip\7zG.exe")) {
    Write-Warning "7-Zip doesn't look installed. The menu needs it: https://www.7-zip.org/"
}

$newCert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($CerPath)
if ($newCert.Subject -ne $Subject) { throw "Unexpected certificate subject: $($newCert.Subject)" }

$existing = Get-AppxPackage -Name "7ZipExplorerExtension" -ErrorAction SilentlyContinue
if ($existing) {
    Write-Host "Removing installed version $($existing.Version)..."
    Remove-AppxPackage -Package $existing.PackageFullName
    Start-Sleep -Seconds 2
}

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

Write-Host "Registering package..."
Add-AppxPackage -Path $Msix

Write-Host "Restarting Explorer..."
Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
Start-Process explorer

Write-Host "Done. Right-click a file to see 7-Zip in the menu."
