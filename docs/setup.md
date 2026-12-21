# Setup

This file sets up a new machine for HealthyFac. Read `README.md` for the product and `CLAUDE.md` for the rules. `docs/workflow.md` explains the scripts and the conventions for work without an agent.

## Tools

Install each tool once. A running Claude Code session sees a new tool only after a restart.

| Tool | Version or minimum | Install command | Used by |
| --- | --- | --- | --- |
| .NET SDK | 10.0.401 (`backend/src/*/Dockerfile`, target `net10.0`) | `winget install Microsoft.DotNet.SDK.10` | The backend build and the backend tests |
| Node.js and npm | Node.js 24.15.0 (`backend/src/Spa/HealthyFac.Spa.Web/Dockerfile`), npm 11.20.0 (`packageManager` of `frontend/package.json` and `keycloak-theme/package.json`) | `winget install OpenJS.NodeJS.24 --version 24.15.0` | `frontend/`, `keycloak-theme/` |
| PowerShell 7 | 7 or newer | `winget install Microsoft.PowerShell` | Every script of `.claude/` and `scripts/` |
| Pester | 6.2.0 | `Install-Module Pester -RequiredVersion 6.2.0 -Scope CurrentUser -Force -SkipPublisherCheck` | `.claude/tests/run-pester.ps1` and the tool tests |
| `jb` (the JetBrains command line tool) | Any | `dotnet tool install JetBrains.ReSharper.GlobalTools -g` | `.claude/hooks/cleanup-changed.ps1` (the C# cleanup) |
| Docker Desktop | A large memory limit (see **Verify Stacks**) | `winget install Docker.DockerDesktop` | The dev stack, the verify stacks, the integration tests |
| `mkcert` | Any | `winget install FiloSottile.mkcert` | The local certificates |
| `git` | Any | `winget install Git.Git` | The worktrees and the commits |
| `fd` | Any | `winget install sharkdp.fd` | File search (`CLAUDE.md`, **Command Line Tools**) |
| `jq` | Any | `winget install jqlang.jq` | JSON queries |
| `yq` | Any | `winget install MikeFarah.yq` | YAML queries |
| `duckdb` | Any | `winget install DuckDB.cli` | SQL over CSV, JSON lines, and Parquet |
| `sd` | Any | `winget install chmln.sd` | A replacement in many files |
| `ast-grep` | Any | `winget install ast-grep.ast-grep` | A search by code structure |
| `bun` | Any | `winget install Oven-sh.Bun` | One-liners and scratch scripts |

## Repository

1.  Clone the repository and open a PowerShell 7 session in its root.
2.  Copy `.env.example` to `.env`. Never commit `.env`. Replace each value `CHANGE_ME` (the empty values of Resend, `RESEND_API_KEY`, `KEYCLOAK_SMTP_USER`, and `KEYCLOAK_SMTP_PASSWORD`, only when you use Resend, with the values in the comments of `.env.example`):
    *   Database and broker secrets: `ConnectionStrings__Database` (the password), `POSTGRES_PASSWORD`, `KEYCLOAK_ADMIN_PASSWORD`, `REDIS_PASSWORD`, `Redis__ConnectionString`, `RABBITMQ_PASSWORD`, `ConnectionStrings__RabbitMq`, `MOSQUITTO_TELEMETRY_PASSWORD`, `MOSQUITTO_SENDER_PASSWORD`.
    *   Keys: `IdEncryption__Keys__0__Key` and `InviteTokens__Keys__0__Secret` (generate each with `openssl rand -base64 32`).
    *   Keycloak client secrets: `KEYCLOAK_AUTH_CLIENT_SECRET`, `KEYCLOAK_CORE_CLIENT_SECRET`, `KEYCLOAK_TELEMETRY_CLIENT_SECRET`, `KEYCLOAK_DOCUMENT_CLIENT_SECRET`, `KEYCLOAK_INSIGHTS_CLIENT_SECRET`.
    *   Insights: `GCLOUD_ADC_FILE` (run `gcloud auth application-default login` once), `GEMINI_PROJECT_ID`, `GEMINI_CHAT_MODEL`, `GEMINI_ASSISTANT_MODEL`, `DOCLING_API_KEY`.
    *   The web app: `PRIMEUI_LICENSE_KEY`.
    *   The browser checks of the agents: `HEALTHYFAC_AGENT_CHROME_DIR` (a folder outside the repo; `scripts/agent-chrome.ps1` stops without it).
3.  Add the dev names to the hosts file `C:\Windows\System32\drivers\etc\hosts` as an administrator: `127.0.0.1 api.healthyfac.test auth.healthyfac.test app.healthyfac.test`. The verify stacks need the 12 names of `docker/certs/README.md`, **Verify stack**.
4.  Create the certificates (`docker/certs/README.md`): `mkcert -install`, the `mkcert -cert-file ...` command of that file, then `pwsh scripts/new-mailpit-cert.ps1`.
5.  Install the packages: `cd frontend && npm ci`, then `cd ../keycloak-theme && npm ci`.

## Docker

### Dev Stack

Only the main checkout runs `docker compose up` for the dev project `healthyfac`. A worktree never does, because the container names and the ports are fixed.

The Core `Initial` migration holds the column `expected_go_live_on`. Recreate a development database after you pull it: stop the 5 services (`docker compose stop core telemetry document insights auth`) and run `docker compose run --rm seeder --reset`, or remove the volume of the dev project only. The reset seeds again with the dates of the new day.

### Verify Stacks

Each worktree checks the UI in its own verify stack (`pwsh scripts/verify-stack.ps1 up`).

*   The script gives the worktree a slot from 1 to 4. Slot `n` is the Compose project `healthyfac-verify-<n>`, the domain `s<n>.hfverify.test`, the gateway port `9443 + n`, and the Mailpit port `8026 + n`. The stack also publishes Grafana on `3000 + n`, the RabbitMQ management UI on `15672 + n`, and the Keycloak admin console on `8180 + n`, all on `127.0.0.1`. `up` prints the URLs.
*   The script acts on the checkout that holds the script file, not on the current folder: run `scripts/verify-stack.ps1` of the worktree whose stack you want.
*   `status`, `stop`, `reset`, and `down` act on the slot of the worktree only. `-Slot <n>` names a slot, and the script refuses a slot that another worktree owns.
*   `stop` stops the containers and keeps the data. `reset` removes the containers and the volumes and keeps the images, so the next `up` starts on clean data and rebuilds only the changed images. `down` also removes the images and the slot.
*   `up` claims the slot with the lock file `slot<n>.lock` in the folder `healthyfac-verify-slots` of the git common folder, so two `up` runs at the same time get different slots. `down` removes the lock file. A crashed, stopped, or reset stack keeps its slot until `down`. The script removes a lock file whose worktree folder is gone and whose slot has no container, so run `down` before you remove a worktree with a stopped stack.
*   The hosts file needs the 12 names of the 4 slots, and the certificate is a wildcard certificate. See `docker/certs/README.md`, **Verify stack**.
*   The script warns when less than 3 GiB of Docker memory is free. Four stacks and the dev stack need a large Docker memory limit.
*   The script checks its pure rules with `pwsh .claude/tests/run-pester.ps1 scripts/tests/verify-slots.tests.ps1`.

### Machine Simulator

The machine simulator sends messages for the machines of the dev stack (`docs/architecture.md`, **Machine Simulator**).

*   Start it: `docker compose --profile simulator up -d simulator`. It waits for Postgres, Mosquitto, Core, and Telemetry. The verify stack starts it with `pwsh scripts/verify-stack.ps1 up -Simulator` (port `8200 + <slot>`).
*   The control API and its page are at `http://127.0.0.1:8088/scalar` (`SIMULATOR_PORT`). The health endpoint is on `SIMULATOR_HEALTH_PORT` (8098).
*   Demo flow: the seed job creates 3 live machines. It also stores 3 pending ingests: apply their machine drafts and their metric and status drafts in the Insights UI to get machines 4 to 6 (`backend/seed/demo/README.md`). Telemetry registers each machine and its definitions. The simulator finds the machines within 1 minute and sends messages from the next second.
*   Stop a machine and start it again:

        curl -X PUT http://127.0.0.1:8088/machines/<machineId>/run -H "Content-Type: application/json" -d "{\"isRunning\": false}"
        curl -X PUT http://127.0.0.1:8088/machines/<machineId>/run -H "Content-Type: application/json" -d "{\"isRunning\": true}"

*   Make a module fail: `curl -X PUT http://127.0.0.1:8088/machines/<machineId>/modules/spindle/mode -H "Content-Type: application/json" -d "{\"mode\": \"failure\"}"`. The modes are `expected`, `draining`, and `failure`. `GET /machines/<machineId>` shows the drain progress of each module.
*   Stop the simulator after a demo: `docker compose stop simulator`. One machine adds 86,400 readings each day, and nothing removes them.

### Docker Address Pool

Docker Desktop gives each network a `/16` subnet from `172.x` by default. Test runs and verify stacks create many networks, and the pool runs out ("all predefined address pools have been fully subnetted").

Set a larger pool in `~/.docker/daemon.json` and restart Docker Desktop:

```json
{ "default-address-pools": [{ "base": "10.200.0.0/16", "size": 24 }] }
```

The pool gives 256 networks of 256 addresses each.

## Feature Worktree

The session of a feature runs in its own worktree. Claude Code takes the Stop hook and the rules from the checkout in which a session starts, and the hook verifies the uncommitted files of the checkout of its own script file through the verification stage. A session that starts in the main checkout never formats, builds, or lints the files of a worktree.

1.  Start the feature: `pwsh .claude/start-feature.ps1 <branch>` (e.g., `feature/late-fees`). It creates the worktree `../HealthyFac-worktrees/<folder name>` on that branch (a new branch starts from `develop`, or from `-BaseBranch <ref>`) and opens the `/spec` session `<folder name>` there (`/spec <folder name>`). `-Quick` opens a quick session (`/quick`) for surgical follow-ups, and `-ReuseBranch` takes an existing branch such as `release/0.9.1`. The spec writer runs the executor and the reviewers as subagents. It starts a new executor for each cycle and resumes it by its agent ID inside the cycle (`agents.md` in the feature folder). It starts a new reviewer for each review task, because a resumed reviewer writes its whole old context to the prompt cache again: the full reviewer (Opus) for the plan review, checkpoints, the last cycle with the branch review, and the close of a cycle with doubts, and the delta reviewer (Sonnet) for every other cycle review: round 1 and the later rounds that `next-review.ps1` gives it. `-Resume` opens the session of an existing feature again.
    *   To stop a subagent, ask the spec writer: it uses `TaskStop`, and the executor keeps its history. A stop with `x` in `/tasks` cancels the agent, so its next task starts a new agent with empty context.
2.  Install the frontend packages in the worktree: `cd frontend && npm ci`.
3.  Install Pester once for the tool tests: `Install-Module Pester -RequiredVersion 6.2.0 -Scope CurrentUser -Force -SkipPublisherCheck`. The runner `.claude/tests/run-pester.ps1` names this command when the module is missing.
4.  Start nothing else. A worktree needs no `.env`: `scripts/verify-stack.ps1` uses the `.env` of the main checkout. A `.env` in the worktree takes precedence.

`ng serve` uses the fixed port 4200, so run it in one worktree at a time.

## Check the Setup

Run these 3 commands. Each one ends with a passing result.

```powershell
dotnet build backend/HealthyFac.slnx
pwsh .claude/run-tests.ps1 -Area backend -Kind unit -Changed
pwsh .claude/tests/run-pester.ps1 .claude/tests/rules.tests.ps1
```