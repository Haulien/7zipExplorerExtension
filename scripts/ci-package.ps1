<#
.SYNOPSIS
    CI only. Packs the MSIX from build\Release, signs it with a self-signed
    certificate created for this run, exports the public .cer, then deletes the
    private key. Output goes to dist\ together with the install scripts.

    The key exists only for the length of this step, so the .cer you trust on
    your PC can never sign anything except the package from this run.
#>
param(
    [Parameter(Mandatory)] [string] $Version
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path $PSScriptRoot -Parent
$BuildDir = Join-Path $ProjectRoot "build\Release"
$SparseDir = Join-Path $ProjectRoot "sparse-package"
$DistDir = Join-Path $ProjectRoot "dist"
$Subject = "CN=7ZipExplorerExtension"

foreach ($f in "7ZipMenu.dll", "7ZipMenuStub.exe") {
    if (-not (Test-Path (Join-Path $BuildDir $f))) { throw "$f not found in $BuildDir. Run build.ps1 first." }
}

# Stage the package contents (same layout as install.ps1).
Remove-Item $SparseDir, $DistDir -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path (Join-Path $SparseDir "Assets"), $DistDir -Force | Out-Null

$manifest = Get-Content (Join-Path $ProjectRoot "manifest\AppxManifest.xml") -Raw
$manifest = $manifest -replace '(<Identity[^>]*?Version=")[^"]+(")', "`${1}$Version`${2}"
Set-Content -Path (Join-Path $SparseDir "AppxManifest.xml") -Value $manifest -Encoding UTF8

Copy-Item (Join-Path $ProjectRoot "src\Package\Images\Square44x44Logo.png") (Join-Path $SparseDir "Assets\placeholder.png")
Copy-Item (Join-Path $BuildDir "7ZipMenu.dll"), (Join-Path $BuildDir "7ZipMenuStub.exe") $SparseDir

# Find makeappx / signtool in the newest Windows SDK.
$kitsRoot = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots").KitsRoot10
$sdkBin = Get-ChildItem (Join-Path $kitsRoot "bin") -Directory | Sort-Object Name -Descending |
    ForEach-Object { Join-Path $_.FullName "x64" } |
    Where-Object { Test-Path (Join-Path $_ "makeappx.exe") } | Select-Object -First 1
if (-not $sdkBin) { throw "makeappx.exe not found in the Windows SDK." }
Write-Host "Using SDK tools from $sdkBin"

$msix = Join-Path $DistDir "7ZipExplorerExtension.msix"
& (Join-Path $sdkBin "makeappx.exe") pack /o /d $SparseDir /nv /p $msix
if ($LASTEXITCODE -ne 0) { throw "makeappx failed ($LASTEXITCODE)" }

# Single-use signing certificate.
$cert = New-SelfSignedCertificate `
    -Type Custom `
    -Subject $Subject `
    -KeyUsage DigitalSignature `
    -KeyExportPolicy NonExportable `
    -FriendlyName "7-Zip Explorer Extension (CI build $Version)" `
    -CertStoreLocation "Cert:\CurrentUser\My" `
    -NotAfter (Get-Date).AddYears(10) `
    -TextExtension @("2.5.29.37={text}1.3.6.1.5.5.7.3.3", "2.5.29.19={text}")

try {
    & (Join-Path $sdkBin "signtool.exe") sign /fd SHA256 /sha1 $cert.Thumbprint $msix
    if ($LASTEXITCODE -ne 0) { throw "signtool failed ($LASTEXITCODE)" }
    Export-Certificate -Cert $cert -FilePath (Join-Path $DistDir "7ZipExplorerExtension.cer") -Type CERT | Out-Null
    Write-Host "Signed with $($cert.Thumbprint)"
}
finally {
    # Throw the private key away.
    $key = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($cert)
    if ($key -is [System.Security.Cryptography.RSACng]) { $key.Key.Delete() }
    Remove-Item -LiteralPath $cert.PSPath -Force
}

Copy-Item (Join-Path $PSScriptRoot "install-release.ps1"), (Join-Path $PSScriptRoot "uninstall.ps1") $DistDir
(Get-FileHash $msix -Algorithm SHA256).Hash | Set-Content (Join-Path $DistDir "SHA256.txt")
Get-ChildItem $DistDir | Format-Table Name, Length
