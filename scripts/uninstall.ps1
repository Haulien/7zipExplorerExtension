<#
.SYNOPSIS
    Removes the 7-Zip Explorer Extension package and its dev signing certificate.
#>

$ErrorActionPreference = "Stop"
$PackageName = "7ZipExplorerExtension"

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

$pkg = Get-AppxPackage -Name $PackageName -ErrorAction SilentlyContinue
if ($pkg) {
    Stop-ExtensionHosts
    Write-Host "Removing package: $($pkg.PackageFullName)"
    Remove-AppxPackage -Package $pkg.PackageFullName
    Write-Host "Package removed."
} else {
    Write-Host "Package '$PackageName' is not installed."
}

# The machine stores need admin; without it, clean the user store and warn.
# CurrentUser\My only holds a key made by older versions of create-certificate.ps1.
$CertSubject = "CN=7ZipExplorerExtension"

# Remove-Item -DeleteKey only exists in Windows PowerShell 5.1.
function Remove-CertAndKey($Cert) {
    $key = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($Cert)
    if ($key -is [System.Security.Cryptography.RSACng]) { $key.Key.Delete() }
    elseif ($key -is [System.Security.Cryptography.RSACryptoServiceProvider]) { $key.PersistKeyInCsp = $false; $key.Clear() }
    Remove-Item -LiteralPath $Cert.PSPath -Force
}

Write-Host "Removing development certificate and trust..."
foreach ($c in @(Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq $CertSubject })) {
    Remove-CertAndKey $c
}
try {
    foreach ($c in @(Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.Subject -eq $CertSubject })) {
        Remove-CertAndKey $c
    }
    $tp = New-Object System.Security.Cryptography.X509Certificates.X509Store("TrustedPeople", "LocalMachine")
    $tp.Open("ReadWrite")
    foreach ($c in @($tp.Certificates)) {
        if ($c.Subject -eq $CertSubject) { $tp.Remove($c) }
    }
    $tp.Close()
    Write-Host "Certificate trust removed."
} catch {
    Write-Warning "Could not remove machine-wide trust (run as Administrator to finish): $($_.Exception.Message)"
}

$oldPfx = Join-Path $PSScriptRoot "dev-cert.pfx"
if (Test-Path $oldPfx) { Remove-Item $oldPfx -Force -ErrorAction SilentlyContinue; Write-Host "Deleted leftover dev-cert.pfx." }

Write-Host "Restarting Explorer..."
Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
Start-Process explorer

Write-Host "Done."
