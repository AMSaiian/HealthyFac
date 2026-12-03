#Requires -Version 7
# Deterministic checks of the Compose files of the verify stack (docker-compose.yml, docker/verify/docker-compose.verify.yml).
# No container starts: the cases read the Compose file and render `docker compose config`.
#
# Cases:
# - Settings split (docker/config/README.md): each .NET service of docker-compose.yml mounts its docker/config file,
#   has no fixed "__" entry in its environment, and its file names no secret.
# - gRPC ports: the Dockerfile of each service with a gRPC port lists and exposes it.
# - Compose: slot 2 renders slot 2 names, ports, and URLs; no VERIFY_SLOT fails with the ":?" message. SPA build: spa builds
#   the Angular development configuration by default, and production with HEALTHYFAC_SPA_BUILD=production.
# - Email variables: the Mailpit values of the dev files, the Resend values, the verify files, the certificate mounts.
# Run:  pwsh .claude/tests/run-pester.ps1 scripts/tests/verify-compose.tests.ps1
# Covers: scripts/verify-stack.ps1, scripts/verify-slots.psm1, .claude/tests/test-helpers.ps1

BeforeDiscovery {
  $repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
  # The one parse of docker-compose.yml. The check reads the raw Compose file, because `docker compose config` replaces
  # every variable, and a fixed value then looks like a value from .env. A .NET service is a service whose Dockerfile is a
  # HealthyFac.<Name>.Web one or the one of the machine simulator or the seed job. Each case carries its block text, its
  # fixed '__' entries, and the secrets of its settings file, so the tests of the run phase parse nothing.
  $blocks = [ordered]@{}
  $service = $null
  foreach ($line in Get-Content (Join-Path $repoRoot 'docker-compose.yml')) {
    $start = [regex]::Match($line, '^  ([a-z0-9-]+):\s*$')
    if ($start.Success) { $service = $start.Groups[1].Value; $blocks[$service] = [Collections.Generic.List[string]]::new(); continue }
    if ($line -match '^\S') { $service = $null }
    if ($service) { $blocks[$service].Add($line) }
  }
  $dotnetServices = @($blocks.Keys | Where-Object { $blocks[$_] -match 'dockerfile:\s*src/(\w+/HealthyFac\.\w+\.Web|Tools/HealthyFac\.(MachineSimulator|Seeder))/Dockerfile' })
  $secretName = '(?i)(password|secret|apikey|^key)$'

  $fixedOf = @{}
  $secretsOf = @{}
  foreach ($name in $dotnetServices) {
    $block = $blocks[$name]
    $fixed = [Collections.Generic.List[string]]::new()
    $isInEnvironment = $false
    for ($i = 0; $i -lt $block.Count; $i++) {
      if ($block[$i] -match '^    environment:') { $isInEnvironment = $true; continue }
      if ($block[$i] -match '^    \S') { $isInEnvironment = $false }
      $entry = [regex]::Match($block[$i], '^      ([A-Za-z0-9_-]+__[A-Za-z0-9_-]+):\s*(.*)$')
      if (-not $isInEnvironment -or -not $entry.Success) { continue }
      $value = $entry.Groups[2].Value.Trim()
      if ($value -in '>-', '>', '|') { $value = $block[$i + 1] }
      if ($value -notmatch '\$\{') { $fixed.Add($entry.Groups[1].Value) }
    }
    $fixedOf[$name] = ($fixed -join ', ')

    $configPath = Join-Path $repoRoot "docker\config\$name.json"
    if ($name -eq 'seeder' -or -not (Test-Path $configPath)) { continue }
    $secrets = [Collections.Generic.List[string]]::new()
    $pending = [Collections.Generic.Stack[object]]::new()
    $pending.Push(@('', (Get-Content $configPath -Raw | ConvertFrom-Json)))
    while ($pending.Count -gt 0) {
      $path, $node = $pending.Pop()
      if ($node -is [pscustomobject]) {
        foreach ($property in $node.PSObject.Properties) {
          if ($property.Name -match $secretName) { $secrets.Add("$path$($property.Name)") }
          $pending.Push(@("$path$($property.Name):", $property.Value))
        }
      } elseif ($node -is [array]) {
        foreach ($item in $node) { $pending.Push(@($path, $item)) }
      } elseif ("$node" -match '(?i)password\s*=') { $secrets.Add("$path (a password in the value)") }
    }
    $secretsOf[$name] = ($secrets -join ', ')
  }

  $script:ServiceCount = @(@{ Count = $dotnetServices.Count; HasSeeder = ($dotnetServices -contains 'seeder') })
  $script:DotnetCases = $dotnetServices | ForEach-Object { @{ Name = $_; Fixed = $fixedOf[$_] } }
  $script:NonSeederCases = $dotnetServices | Where-Object { $_ -ne 'seeder' } | ForEach-Object {
    @{ Name = $_; Block = ($blocks[$_] -join "`n"); Secrets = $secretsOf[$_] } }
  $seederBlock = $blocks['seeder'] -join "`n"
  $script:SeederHosts = 'core', 'telemetry', 'document', 'insights', 'auth' | ForEach-Object {
    @{ HostName = $_; SeederBlock = $seederBlock; HostBlock = ($blocks[$_] -join "`n") } }
  $script:SeederDemo = @(@{ SeederBlock = $seederBlock })
  $script:BlockCases = $blocks.Keys | ForEach-Object { @{ Name = $_; Block = ($blocks[$_] -join "`n") } }
  $script:GrpcCases = @(Get-ChildItem (Join-Path $repoRoot 'backend\src') -Recurse -Filter appsettings.json |
      Where-Object { $_.FullName -match '\\HealthyFac\.\w+\.Web\\appsettings\.json$' } | ForEach-Object {
        $grpc = (Get-Content $_.FullName -Raw | ConvertFrom-Json).PSObject.Properties['Grpc']?.Value
        $port = if ($grpc) { $grpc.PSObject.Properties['Port']?.Value }
        if ($port) { @{ ServiceName = (Split-Path $_.DirectoryName -Leaf); Port = $port; SettingsDirectory = $_.DirectoryName } }
      })
  $script:MailpitKeys = 'KEYCLOAK_SMTP_HOST', 'KEYCLOAK_SMTP_PORT', 'KEYCLOAK_SMTP_SSL', 'KEYCLOAK_SMTP_AUTH', 'KEYCLOAK_SMTP_USER',
    'KEYCLOAK_SMTP_PASSWORD', 'EMAIL_FROM_ADDRESS', 'EMAIL_FROM_NAME' | ForEach-Object { @{ Key = $_ } }
}

Describe 'verify-compose' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../.claude/tests/test-helpers.ps1')
    $script:Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
    Import-Module (Join-Path $script:Repo 'scripts\verify-slots.psm1') -Force

    $script:SlotVariableNames = @(
      'VERIFY_SLOT', 'HEALTHYFAC_DOMAIN', 'GATEWAY_PORT', 'MAILPIT_UI_PORT', 'GRAFANA_PORT', 'RABBITMQ_MANAGEMENT_PORT',
      'KEYCLOAK_PORT', 'SIMULATOR_PORT', 'HEALTHYFAC_SPA_BUILD'
    )

    function Set-Slot2Variables {
      $s = Get-VerifySlotValues -Slot 2
      $env:VERIFY_SLOT = '2'
      $env:HEALTHYFAC_DOMAIN = $s.Domain
      $env:GATEWAY_PORT = "$($s.GatewayPort)"
      $env:MAILPIT_UI_PORT = "$($s.MailpitPort)"
      $env:GRAFANA_PORT = "$($s.GrafanaPort)"
      $env:RABBITMQ_MANAGEMENT_PORT = "$($s.RabbitMqUiPort)"
      $env:KEYCLOAK_PORT = "$($s.KeycloakPort)"
      $env:SIMULATOR_PORT = "$($s.SimulatorPort)"
    }

    function Get-ComposeJson([string] $Project, [string[]] $EnvFiles, [string[]] $ComposeFiles) {
      $a = @('compose', '-p', $Project, '--profile', 'simulator', '--project-directory', $script:Repo)
      foreach ($f in $EnvFiles) { $a += @('--env-file', $f) }
      foreach ($f in $ComposeFiles) { $a += @('-f', $f) }
      $a += @('config', '--format', 'json')
      $out = & docker @a 2>&1
      [pscustomobject]@{ ExitCode = $LASTEXITCODE; Text = ($out -join "`n") }
    }

    function Save-Environment([string[]] $Names) {
      $saved = @{}
      foreach ($name in $Names) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
      $saved
    }

    function Restore-Environment([hashtable] $Saved) {
      foreach ($name in $Saved.Keys) { [Environment]::SetEnvironmentVariable($name, $Saved[$name]) }
    }
  }

  Context 'Settings split' {
    It 'docker-compose.yml has the .NET services' -ForEach $script:ServiceCount {
      $Count | Should-BeGreaterThanOrEqual 8
    }
    It '<Name> has no fixed ''__'' entry in its environment' -ForEach $script:DotnetCases {
      $Fixed | Should-BeEmptyString
    }
    It 'seeder mounts docker/config/<HostName>.json for the <HostName> host' -ForEach $script:SeederHosts {
      $hostMount = "./docker/config/$HostName.json:/app/services/$HostName/appsettings.Deployment.json:ro"
      $hostFile = Join-Path $script:Repo "docker\config\$HostName.json"
      [bool]($SeederBlock -match [regex]::Escape($hostMount)) | Should-BeTrue
      (Test-Path $hostFile) | Should-BeTrue
    }
    It 'seeder mounts backend/seed/demo read-only' -ForEach $script:SeederDemo {
      [bool]($SeederBlock -match [regex]::Escape('./backend/seed/demo:/app/seed/demo:ro')) | Should-BeTrue
    }
    It '<Name> mounts docker/config/<Name>.json' -ForEach $script:NonSeederCases {
      $mount = "./docker/config/$Name.json:/app/appsettings.Deployment.json:ro"
      [bool]($Block -match [regex]::Escape($mount)) | Should-BeTrue
      (Test-Path (Join-Path $script:Repo "docker\config\$Name.json")) | Should-BeTrue
    }
    It 'docker/config/<Name>.json names no secret' -ForEach $script:NonSeederCases {
      $Secrets | Should-BeEmptyString
    }
    It '<Name> has no Seeding__ or HEALTHYFAC_TEST_ entry' -ForEach $script:BlockCases {
      [bool]($Block -match 'Seeding__|HEALTHYFAC_TEST_') | Should-BeFalse
    }
    It '<HostName> waits for the seeder (service_completed_successfully)' -ForEach $script:SeederHosts {
      $HostBlock | Should-MatchString '(?m)^      seeder:\s*\n        condition: service_completed_successfully'
    }
    It 'docker-compose.yml has the seeder service' -ForEach $script:ServiceCount {
      $HasSeeder | Should-BeTrue
    }
  }

  Context 'gRPC ports' {
    It '<ServiceName> lists the gRPC port <Port> in ASPNETCORE_HTTP_PORTS' -ForEach $script:GrpcCases {
      $dockerfileText = Get-Content (Join-Path $SettingsDirectory 'Dockerfile') -Raw
      [bool]($dockerfileText -match "ASPNETCORE_HTTP_PORTS=[\d;]*\b$Port\b") | Should-BeTrue
    }
    It '<ServiceName> exposes the gRPC port <Port>' -ForEach $script:GrpcCases {
      $dockerfileText = Get-Content (Join-Path $SettingsDirectory 'Dockerfile') -Raw
      [bool]($dockerfileText -match "(?m)^EXPOSE[\d ]*\b$Port\b") | Should-BeTrue
    }
  }

  Context 'Compose' {
    BeforeAll {
      $verifyEnvFiles = @((Join-Path $script:Repo '.env.example'), (Join-Path $script:Repo '.env.verify'))
      $verifyComposeFiles = @((Join-Path $script:Repo 'docker-compose.yml'), (Join-Path $script:Repo 'docker\verify\docker-compose.verify.yml'))
      $saved = Save-Environment $script:SlotVariableNames
      try {
        [Environment]::SetEnvironmentVariable('HEALTHYFAC_SPA_BUILD', $null)
        Set-Slot2Variables
        $script:Rendered = Get-ComposeJson 'healthyfac-verify-2' $verifyEnvFiles $verifyComposeFiles
        $script:C = $script:Rendered.Text | ConvertFrom-Json
        $script:Names = @($script:C.services.PSObject.Properties | ForEach-Object { $_.Value.container_name })
        $script:Images = @($script:C.services.PSObject.Properties | ForEach-Object { $_.Value.PSObject.Properties['image']?.Value } | Where-Object { $_ -match ':local$' })

        $env:HEALTHYFAC_SPA_BUILD = 'production'
        $script:Production = (Get-ComposeJson 'healthyfac-verify-2' $verifyEnvFiles $verifyComposeFiles).Text | ConvertFrom-Json
        [Environment]::SetEnvironmentVariable('HEALTHYFAC_SPA_BUILD', $null)

        Remove-Item Env:VERIFY_SLOT
        $script:WithoutSlot = Get-ComposeJson 'healthyfac-verify-2' $verifyEnvFiles $verifyComposeFiles
      }
      finally {
        Restore-Environment $saved
      }
    }
    It 'compose config renders for slot 2' { $script:Rendered.ExitCode | Should-Be 0 }
    It 'project name' { $script:C.name | Should-Be 'healthyfac-verify-2' }
    It 'every container name starts with healthyfac-verify-2-' {
      @($script:Names | Where-Object { $_ -notmatch '^healthyfac-verify-2-' }).Count | Should-Be 0
    }
    It 'every built image tag starts with healthyfac-verify-2/' {
      @($script:Images | Where-Object { $_ -notmatch '^healthyfac-verify-2/' }).Count | Should-Be 0
      $script:Images.Count | Should-BeGreaterThanOrEqual 6
    }
    It 'gateway port 9445' { [int]$script:C.services.gateway.ports[0].published | Should-Be 9445 }
    It 'mailpit port 8028' { [int]$script:C.services.mailpit.ports[0].published | Should-Be 8028 }
    It 'grafana port 3002 only' {
      [int]$script:C.services.lgtm.ports[0].published | Should-Be 3002
      @($script:C.services.lgtm.ports).Count | Should-Be 1
    }
    It 'rabbitmq management port 15674 only' {
      [int]$script:C.services.rabbitmq.ports[0].published | Should-Be 15674
      @($script:C.services.rabbitmq.ports).Count | Should-Be 1
    }
    It 'keycloak admin port 8182 matches KC_HOSTNAME_ADMIN' {
      [int]$script:C.services.keycloak.ports[0].published | Should-Be 8182
      $script:C.services.keycloak.environment.KC_HOSTNAME_ADMIN | Should-Be 'http://localhost:8182'
    }
    It 'simulator port 8202 only, in the slot 2 container' {
      [int]$script:C.services.simulator.ports[0].published | Should-Be 8202
      @($script:C.services.simulator.ports).Count | Should-Be 1
      $script:C.services.simulator.container_name | Should-Be 'healthyfac-verify-2-simulator'
    }
    It 'simulator image tag uses slot 2' { $script:C.services.simulator.image | Should-Be 'healthyfac-verify-2/simulator:local' }
    It 'Jwt__Issuer uses slot 2' {
      $issuer = $script:C.services.core.environment.Jwt__Issuer
      [bool]($issuer -eq 'https://auth.s2.hfverify.test:9445/realms/healthyfac' -or $issuer -like 'https://auth.s2.hfverify.test:9445*') | Should-BeTrue
    }
    It 'KC_HOSTNAME uses slot 2' { $script:C.services.keycloak.environment.KC_HOSTNAME | Should-BeLikeString 'https://auth.s2.hfverify.test:9445*' }
    It 'InviteLinks__SpaBaseUrl uses slot 2' { $script:C.services.core.environment.InviteLinks__SpaBaseUrl | Should-BeLikeString 'https://app.s2.hfverify.test:9445*' }
    It 'Cors__AllowedOrigins__0 uses slot 2' { $script:C.services.gateway.environment.Cors__AllowedOrigins__0 | Should-BeLikeString 'https://app.s2.hfverify.test:9445*' }
    It 'gateway Match__Hosts uses slot 2' {
      @($script:C.services.gateway.environment.PSObject.Properties | Where-Object { $_.Name -like '*Match__Hosts*' -and $_.Value -like '*s2.hfverify.test*' }).Count | Should-BeGreaterThanOrEqual 1
    }
    It 'spa builds the development configuration without HEALTHYFAC_SPA_BUILD' {
      $script:C.services.spa.build.args.SPA_BUILD_CONFIGURATION | Should-Be 'development'
    }
    It 'spa builds the production configuration with HEALTHYFAC_SPA_BUILD=production' {
      $script:Production.services.spa.build.args.SPA_BUILD_CONFIGURATION | Should-Be 'production'
    }
    It 'no VERIFY_SLOT fails with the ":?" message' {
      $script:WithoutSlot.ExitCode | Should-NotBe 0
      $script:WithoutSlot.Text | Should-MatchString 'run scripts/verify-stack.ps1'
    }
  }

  Context 'Email variables' {
    BeforeAll {
      $emailProject = 'healthyfac-email-check'
      $devEnv = Join-Path $script:Repo '.env.example'
      $devCompose = Join-Path $script:Repo 'docker-compose.yml'
      $verifyEnv = Join-Path $script:Repo '.env.verify'
      $verifyCompose = Join-Path $script:Repo 'docker\verify\docker-compose.verify.yml'
      $emailDir = Join-Path $TestDrive "hf-email-vars-$([guid]::NewGuid().ToString('N'))"
      $emailVariableNames = @(
        'EMAIL_PROVIDER', 'EMAIL_FROM_ADDRESS', 'EMAIL_FROM_NAME', 'RESEND_API_KEY', 'KEYCLOAK_SMTP_HOST', 'KEYCLOAK_SMTP_PORT',
        'KEYCLOAK_SMTP_SSL', 'KEYCLOAK_SMTP_AUTH', 'KEYCLOAK_SMTP_USER', 'KEYCLOAK_SMTP_PASSWORD'
      )
      $emailSaved = Save-Environment ($emailVariableNames + $script:SlotVariableNames)
      try {
        New-Item -ItemType Directory -Path $emailDir | Out-Null
        foreach ($name in $emailSaved.Keys) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
        $script:MailpitKeycloak = [ordered]@{
          KEYCLOAK_SMTP_HOST = 'mailpit'; KEYCLOAK_SMTP_PORT = '1025'; KEYCLOAK_SMTP_SSL = 'true'; KEYCLOAK_SMTP_AUTH = 'false'
          KEYCLOAK_SMTP_USER = ''; KEYCLOAK_SMTP_PASSWORD = ''; EMAIL_FROM_ADDRESS = 'noreply@healthyfac.local'; EMAIL_FROM_NAME = 'HealthyFac'
        }

        $script:Dev = Get-ComposeJson $emailProject @($devEnv) @($devCompose)
        $script:D = $script:Dev.Text | ConvertFrom-Json

        function Test-ReadOnlyBind($Service, [string] $Target, [string] $SourceSuffix) {
          $bind = @($Service.volumes | Where-Object { $_.type -eq 'bind' -and $_.target -eq $Target })
          $bind.Count -eq 1 -and $bind[0].read_only -eq $true -and (($bind[0].source -replace '\\', '/') -like "*$SourceSuffix")
        }
        $mailpit = $script:D.services.mailpit
        $script:MailpitTlsCert = $mailpit.environment.MP_SMTP_TLS_CERT
        $script:MailpitTlsKey = $mailpit.environment.MP_SMTP_TLS_KEY
        $script:MailpitRequireTls = $mailpit.environment.MP_SMTP_REQUIRE_TLS
        $script:MailpitCertMount = Test-ReadOnlyBind $mailpit '/certs/mailpit.pem' 'docker/certs/mailpit.pem'
        $script:MailpitKeyMount = Test-ReadOnlyBind $mailpit '/certs/mailpit-key.pem' 'docker/certs/mailpit-key.pem'
        $script:KeycloakMount = Test-ReadOnlyBind $script:D.services.keycloak '/opt/keycloak/conf/truststores/mkcert-root-ca.pem' 'docker/certs/mkcert-root-ca.pem'
        $script:CoreCertDir = $script:D.services.core.environment.SSL_CERT_DIR
        $script:CoreRootMount = Test-ReadOnlyBind $script:D.services.core '/certs/ca/mkcert-root-ca.pem' 'docker/certs/mkcert-root-ca.pem'
        $script:SeederCertDir = $script:D.services.seeder.environment.SSL_CERT_DIR
        $script:SeederRootMount = Test-ReadOnlyBind $script:D.services.seeder '/certs/ca/mkcert-root-ca.pem' 'docker/certs/mkcert-root-ca.pem'

        $coreSettings = Get-Content (Join-Path $script:Repo 'docker\config\core.json') -Raw | ConvertFrom-Json
        $webSettings = Get-Content (Join-Path $script:Repo 'backend\src\Core\HealthyFac.Core.Web\appsettings.json') -Raw | ConvertFrom-Json
        $script:SmtpSecurity = $coreSettings.Smtp.Security
        $script:SmtpRevocation = $coreSettings.Smtp.IsRevocationCheckEnabled
        $script:WebRevocation = $webSettings.Smtp.PSObject.Properties['IsRevocationCheckEnabled']?.Value

        $noProvider = Join-Path $emailDir 'no-provider.env'
        Get-Content $devEnv | Where-Object { $_ -notmatch '^EMAIL_PROVIDER=' } | Set-Content $noProvider
        $script:Missing = Get-ComposeJson $emailProject @($noProvider) @($devCompose)

        $resendEnv = Join-Path $emailDir 'resend.env'
        $resendLines = @(Get-Content $devEnv | Where-Object { $_ -notmatch '^(EMAIL_PROVIDER|EMAIL_FROM_ADDRESS|RESEND_API_KEY|KEYCLOAK_SMTP_[A-Z]+)=' })
        $resendLines += @(
          'EMAIL_PROVIDER=Resend', 'EMAIL_FROM_ADDRESS=onboarding@resend.dev', 'RESEND_API_KEY=re_test_token',
          'KEYCLOAK_SMTP_HOST=smtp.resend.com', 'KEYCLOAK_SMTP_PORT=465', 'KEYCLOAK_SMTP_SSL=true', 'KEYCLOAK_SMTP_AUTH=true',
          'KEYCLOAK_SMTP_USER=resend', 'KEYCLOAK_SMTP_PASSWORD=${RESEND_API_KEY}'
        )
        Set-Content $resendEnv $resendLines
        $script:Resend = Get-ComposeJson $emailProject @($resendEnv) @($devCompose)
        $script:R = $script:Resend.Text | ConvertFrom-Json

        Set-Slot2Variables
        $script:Verify = Get-ComposeJson $emailProject @($resendEnv, $verifyEnv) @($devCompose, $verifyCompose)
        $script:V = $script:Verify.Text | ConvertFrom-Json
      }
      finally {
        foreach ($name in $emailSaved.Keys) {
          if ($null -eq $emailSaved[$name]) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
          else { [Environment]::SetEnvironmentVariable($name, $emailSaved[$name]) }
        }
      }
    }
    It 'AC13: compose config renders with .env.example and docker-compose.yml only' { $script:Dev.ExitCode | Should-Be 0 }
    It 'AC13: keycloak-config <Key> has the Mailpit value' -ForEach $script:MailpitKeys {
      [string]$script:D.services.'keycloak-config'.environment.$Key | Should-Be $script:MailpitKeycloak[$Key]
    }
    It 'AC13: core Email__Provider is Smtp' { $script:D.services.core.environment.Email__Provider | Should-Be 'Smtp' }
    It 'AC13: core Email__FromAddress' { $script:D.services.core.environment.Email__FromAddress | Should-Be $script:MailpitKeycloak.EMAIL_FROM_ADDRESS }
    It 'AC13: core Email__FromName' { $script:D.services.core.environment.Email__FromName | Should-Be $script:MailpitKeycloak.EMAIL_FROM_NAME }
    It 'AC13: core Resend__ApiToken is empty' { [string]$script:D.services.core.environment.Resend__ApiToken | Should-BeEmptyString }
    It 'AC13: seeder Services__Core__Email__Provider is Smtp' { $script:D.services.seeder.environment.Services__Core__Email__Provider | Should-Be 'Smtp' }
    It 'AC13: seeder Services__Core__Email__FromAddress' { $script:D.services.seeder.environment.Services__Core__Email__FromAddress | Should-Be $script:MailpitKeycloak.EMAIL_FROM_ADDRESS }
    It 'AC13: seeder Services__Core__Email__FromName' { $script:D.services.seeder.environment.Services__Core__Email__FromName | Should-Be $script:MailpitKeycloak.EMAIL_FROM_NAME }
    It 'AC13: seeder Services__Core__Resend__ApiToken is empty' { [string]$script:D.services.seeder.environment.Services__Core__Resend__ApiToken | Should-BeEmptyString }
    It 'AC24: mailpit takes the TLS certificate and requires TLS' {
      $script:MailpitTlsCert | Should-Be '/certs/mailpit.pem'
      $script:MailpitTlsKey | Should-Be '/certs/mailpit-key.pem'
      $script:MailpitRequireTls | Should-Be 'true'
    }
    It 'AC24: mailpit mounts the certificate and the key read-only' {
      $script:MailpitCertMount | Should-BeTrue
      $script:MailpitKeyMount | Should-BeTrue
    }
    It 'AC24: keycloak mounts the mkcert root in its truststores read-only' { $script:KeycloakMount | Should-BeTrue }
    It 'AC24: core trusts the mkcert root through SSL_CERT_DIR' {
      $script:CoreCertDir | Should-Be '/etc/ssl/certs:/certs/ca'
      $script:CoreRootMount | Should-BeTrue
    }
    It 'AC24: seeder trusts the mkcert root through SSL_CERT_DIR' {
      $script:SeederCertDir | Should-Be '/etc/ssl/certs:/certs/ca'
      $script:SeederRootMount | Should-BeTrue
    }
    It 'AC28: docker/config/core.json uses SslOnConnect without the revocation check' {
      $script:SmtpSecurity | Should-Be 'SslOnConnect'
      $script:SmtpRevocation | Should-Be $false
    }
    It 'AC28: appsettings.json of Core sets no IsRevocationCheckEnabled' { Should-BeNull -Actual $script:WebRevocation }
    It 'AC14: a missing EMAIL_PROVIDER fails with the ":?" message' {
      $script:Missing.ExitCode | Should-NotBe 0
      $script:Missing.Text | Should-MatchString 'set EMAIL_PROVIDER in \.env'
    }
    It 'AC15: compose config renders with the Resend values' { $script:Resend.ExitCode | Should-Be 0 }
    It 'AC15: core Email__Provider is Resend' { $script:R.services.core.environment.Email__Provider | Should-Be 'Resend' }
    It 'AC15: core Resend__ApiToken holds the key' { $script:R.services.core.environment.Resend__ApiToken | Should-Be 're_test_token' }
    It 'AC15: keycloak-config KEYCLOAK_SMTP_PASSWORD holds the key' { $script:R.services.'keycloak-config'.environment.KEYCLOAK_SMTP_PASSWORD | Should-Be 're_test_token' }
    It 'AC15: compose config renders with the Resend values and the verify files' { $script:Verify.ExitCode | Should-Be 0 }
    It 'AC15: the verify files give keycloak-config <Key> the Mailpit value' -ForEach $script:MailpitKeys {
      [string]$script:V.services.'keycloak-config'.environment.$Key | Should-Be $script:MailpitKeycloak[$Key]
    }
    It 'AC15: the verify files give core Email__Provider Smtp' { $script:V.services.core.environment.Email__Provider | Should-Be 'Smtp' }
    It 'AC15: the verify files give core Email__FromAddress the Mailpit value' { $script:V.services.core.environment.Email__FromAddress | Should-Be $script:MailpitKeycloak.EMAIL_FROM_ADDRESS }
    It 'AC15: the verify files give core Email__FromName' { $script:V.services.core.environment.Email__FromName | Should-Be $script:MailpitKeycloak.EMAIL_FROM_NAME }
    It 'AC15: the verify files give core Resend__ApiToken the empty value' { [string]$script:V.services.core.environment.Resend__ApiToken | Should-BeEmptyString }
    It 'AC15: the verify files give seeder Services__Core__Email__Provider Smtp' { $script:V.services.seeder.environment.Services__Core__Email__Provider | Should-Be 'Smtp' }
    It 'AC15: the verify files give seeder Services__Core__Email__FromAddress' { $script:V.services.seeder.environment.Services__Core__Email__FromAddress | Should-Be $script:MailpitKeycloak.EMAIL_FROM_ADDRESS }
    It 'AC15: the verify files give seeder Services__Core__Email__FromName' { $script:V.services.seeder.environment.Services__Core__Email__FromName | Should-Be $script:MailpitKeycloak.EMAIL_FROM_NAME }
    It 'AC15: the verify files give seeder Services__Core__Resend__ApiToken the empty value' { [string]$script:V.services.seeder.environment.Services__Core__Resend__ApiToken | Should-BeEmptyString }
  }
}
