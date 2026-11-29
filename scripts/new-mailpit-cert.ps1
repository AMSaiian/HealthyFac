#Requires -Version 7
# new-mailpit-cert.ps1 - creates the files that let Mailpit accept SMTP over implicit TLS, with mkcert:
#   mailpit.pem, mailpit-key.pem   the Mailpit certificate for the names mailpit, localhost, and 127.0.0.1
#   mkcert-root-ca.pem             a copy of rootCA.pem of mkcert (never the root key), for the containers that trust it
# Cases:
# - A file is missing, or the certificate lacks one of the 3 names: the script creates the certificate with mkcert.
# - mkcert-root-ca.pem is missing: the script copies rootCA.pem from the folder that `mkcert -CAROOT` prints.
# - Every file is present and the certificate is complete: the script changes nothing and runs no mkcert command.
# - A file must be created and mkcert is not installed: the script fails (docker/certs/README.md).
# Run:  pwsh scripts/new-mailpit-cert.ps1 [-Directory <folder>]
param(
  [string]$Directory = (Join-Path (Split-Path $PSScriptRoot -Parent) 'docker/certs')
)

$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'verify-slots.psm1') -Force

$certificateNames = @('mailpit', 'localhost', '127.0.0.1')
$certFile = Join-Path $Directory 'mailpit.pem'
$keyFile = Join-Path $Directory 'mailpit-key.pem'
$rootFile = Join-Path $Directory 'mkcert-root-ca.pem'

$present = @(Get-CertificateNames -CertFile $certFile -KeyFile $keyFile)
$isCertificateIncomplete = [bool]($certificateNames | Where-Object { $_ -notin $present })
$isRootMissing = -not (Test-Path $rootFile)

if (-not ($isCertificateIncomplete -or $isRootMissing)) {
  Write-Host 'The Mailpit certificate files are complete.'
  return
}

if (-not (Get-Command mkcert -ErrorAction SilentlyContinue)) {
  Write-Error 'mkcert is not installed. See docker/certs/README.md.'
}

if ($isCertificateIncomplete) {
  & mkcert -cert-file $certFile -key-file $keyFile @certificateNames
  if ($LASTEXITCODE -ne 0) { Write-Error 'mkcert failed to create the Mailpit certificate.' }
  Write-Host "Created mailpit.pem and mailpit-key.pem for $($certificateNames -join ', ')."
}

if ($isRootMissing) {
  $caRoot = (& mkcert -CAROOT) | Select-Object -First 1
  Copy-Item (Join-Path $caRoot 'rootCA.pem') $rootFile
  Write-Host 'Copied the mkcert root CA to mkcert-root-ca.pem.'
}
