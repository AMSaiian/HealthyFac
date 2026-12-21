#Requires -Version 7
# Deterministic checks of the Mailpit certificate script (scripts/new-mailpit-cert.ps1) with a test mkcert function.
#
# Cases:
# - Mailpit certificate: creates the 3 files with a test mkcert, changes nothing when they are complete, renews an
#   incomplete certificate, copies a missing root, and fails without mkcert.
# - up of verify-stack.ps1 creates the certificate after Assert-Certificate and before the compose calls.
# Run:  pwsh .claude/tests/run-pester.ps1 scripts/tests/new-mailpit-cert.tests.ps1
# Covers: scripts/new-mailpit-cert.ps1, scripts/verify-slots.psm1, scripts/verify-stack.ps1, .claude/tests/test-helpers.ps1

Describe 'new-mailpit-cert.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../.claude/tests/test-helpers.ps1')
    $script:Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
    Import-Module (Join-Path $script:Repo 'scripts\verify-slots.psm1') -Force

    function Get-Failure([scriptblock] $Action) {
      try { & $Action | Out-Null } catch { return $_.Exception.Message }
      return $null
    }

    function Get-FileStamps([string] $Folder) {
      (Get-ChildItem $Folder -File | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.LastWriteTimeUtc.Ticks)" }) -join ';'
    }
  }

  Context 'Mailpit certificate' {
    BeforeAll {
      $certScript = Join-Path $script:Repo 'scripts\new-mailpit-cert.ps1'
      $certDir = Join-Path $TestDrive "hf-mailpit-cert-$([guid]::NewGuid().ToString('N'))"
      $caDir = Join-Path $certDir 'ca-root'
      $certFolder = Join-Path $certDir 'certs'
      $originalPath = $env:PATH
      $global:mkcertCertCalls = 0
      $global:mkcertCaDir = $caDir

      function mkcert {
        if ($args[0] -eq '-CAROOT') { return $global:mkcertCaDir }
        $global:mkcertCertCalls++
        $certFile = $args[1]
        $keyFile = $args[3]
        $names = @($args | Select-Object -Skip 4)
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
          'CN=test', $rsa, [System.Security.Cryptography.HashAlgorithmName]::SHA256,
          [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $san = [System.Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
        foreach ($name in $names) {
          $address = $null
          if ([System.Net.IPAddress]::TryParse($name, [ref]$address)) { $san.AddIpAddress($address) } else { $san.AddDnsName($name) }
        }
        $request.CertificateExtensions.Add($san.Build())
        $certificate = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddDays(-1), [DateTimeOffset]::UtcNow.AddDays(30))
        Set-Content -Path $certFile -Value $certificate.ExportCertificatePem()
        Set-Content -Path $keyFile -Value $rsa.ExportPkcs8PrivateKeyPem()
        $global:LASTEXITCODE = 0
      }

      try {
        New-Item -ItemType Directory -Path $caDir, $certFolder | Out-Null
        Set-Content -Path (Join-Path $caDir 'rootCA.pem') -Value 'test root ca'
        $script:WantedNames = @('mailpit', 'localhost', '127.0.0.1')
        $certPem = Join-Path $certFolder 'mailpit.pem'
        $keyPem = Join-Path $certFolder 'mailpit-key.pem'
        $rootPem = Join-Path $certFolder 'mkcert-root-ca.pem'

        & $certScript -Directory $certFolder | Out-Null
        $script:Created = @(Get-CertificateNames -CertFile $certPem -KeyFile $keyPem)
        $script:HasCert = Test-Path $certPem
        $script:HasKey = Test-Path $keyPem
        $script:HasRoot = Test-Path $rootPem
        $script:RootText = Get-Content $rootPem -Raw
        $script:CaText = Get-Content (Join-Path $caDir 'rootCA.pem') -Raw

        $callsBefore = $global:mkcertCertCalls
        $stampsBefore = Get-FileStamps $certFolder
        & $certScript -Directory $certFolder | Out-Null
        $script:SecondRunCalls = $global:mkcertCertCalls - $callsBefore
        $script:StampsBefore = $stampsBefore
        $script:StampsAfter = Get-FileStamps $certFolder

        & mkcert -cert-file $certPem -key-file $keyPem mailpit localhost
        $callsBefore = $global:mkcertCertCalls
        & $certScript -Directory $certFolder | Out-Null
        $script:RenewCalls = $global:mkcertCertCalls - $callsBefore
        $script:Recreated = @(Get-CertificateNames -CertFile $certPem -KeyFile $keyPem)

        Remove-Item $rootPem
        $callsBefore = $global:mkcertCertCalls
        & $certScript -Directory $certFolder | Out-Null
        $script:RootCopied = Test-Path $rootPem
        $script:RootCalls = $global:mkcertCertCalls - $callsBefore

        Remove-Item Function:\mkcert
        $emptyPath = Join-Path $certDir 'empty-path'
        New-Item -ItemType Directory -Path $emptyPath | Out-Null
        $emptyFolder = Join-Path $certDir 'empty'
        New-Item -ItemType Directory -Path $emptyFolder | Out-Null
        $env:PATH = $emptyPath
        $script:NoMkcertFailure = Get-Failure { & $certScript -Directory $emptyFolder }
        $env:PATH = $originalPath
      }
      finally {
        $env:PATH = $originalPath
        if (Test-Path Function:\mkcert) { Remove-Item Function:\mkcert }
        Remove-Variable mkcertCertCalls, mkcertCaDir -Scope Global -ErrorAction SilentlyContinue
      }

      $stackText = Get-Content (Join-Path $script:Repo 'scripts\verify-stack.ps1') -Raw
      $upBranch = $stackText.Substring($stackText.IndexOf("'up' {", [StringComparison]::Ordinal))
      $script:AssertAt = $upBranch.IndexOf('Assert-Certificate', [StringComparison]::Ordinal)
      $script:CreateAt = $upBranch.IndexOf('new-mailpit-cert.ps1', [StringComparison]::Ordinal)
      $script:ComposeAt = $upBranch.IndexOf('Get-VerifyUpComposeCalls', [StringComparison]::Ordinal)
    }
    It 'AC22: an empty folder gets the 3 files' {
      $script:HasCert | Should-BeTrue
      $script:HasKey | Should-BeTrue
      $script:HasRoot | Should-BeTrue
    }
    It 'AC22: the certificate holds mailpit, localhost, and 127.0.0.1' {
      @($script:WantedNames | Where-Object { $_ -notin $script:Created }).Count | Should-Be 0
    }
    It 'AC22: mkcert-root-ca.pem equals rootCA.pem' { $script:RootText | Should-Be $script:CaText }
    It 'AC22: a second run makes no certificate' { $script:SecondRunCalls | Should-Be 0 }
    It 'AC22: a second run keeps the write times of the 3 files' { $script:StampsAfter | Should-Be $script:StampsBefore }
    It 'AC22: a certificate without 127.0.0.1 is created again with the 3 names' {
      $script:RenewCalls | Should-Be 1
      @($script:WantedNames | Where-Object { $_ -notin $script:Recreated }).Count | Should-Be 0
    }
    It 'AC22: a missing root file is copied and no certificate is made' {
      $script:RootCopied | Should-BeTrue
      $script:RootCalls | Should-Be 0
    }
    It 'AC22: no mkcert fails with a message that names docker/certs/README.md' {
      "$($script:NoMkcertFailure)" | Should-MatchString 'docker/certs/README.md'
    }
    It 'AC23: up creates the Mailpit certificate after Assert-Certificate and before the compose calls' {
      $script:AssertAt | Should-BeGreaterThanOrEqual 0
      $script:CreateAt | Should-BeGreaterThan $script:AssertAt
      $script:ComposeAt | Should-BeGreaterThan $script:CreateAt
    }
  }
}
