# HealthyFac

`docs/setup.md` sets up a machine; `docs/workflow.md` explains the scripts and the conventions for work without an agent.

HealthyFac is a monitoring and maintenance system for industrial equipment. Read `README.md` for the product domain and goals before you design a feature. Read `docs/architecture.md` for the service boundaries, data ownership, messaging, and identity decisions. Update it when a decision changes.

HealthyFac is built using a strict layered Clean Architecture: Domain, Application, Infrastructure, and Web.

## Repository Layout
*   `backend/src/Core/` — the Core microservice (Domain, Application, Infrastructure, Web).
*   `backend/src/Shared/` — shared layer libraries referenced by every microservice.
*   `backend/tests/` — unit and integration test projects.
*   `docs/` — architecture and design documents. File names are kebab-case.
*   `frontend/` — Angular 22 app (PrimeNG, Tailwind, ngx-translate, SignalStore).
*   `.claude/` — rules, commands, agents, hooks, and the flow scripts. `scripts/` — the verify stack. The tool scripts are PowerShell 7; do not port them to bash or WSL.
*   Feature flow: `/spec <feature>` (`.claude/commands/spec.md`) is the only session of the generic flow of a feature; a quick session (`/quick`) can run beside it on the same branch. The `/spec` session runs the executor and the reviewer subagents (`.claude/agents/`) and routes their handoffs. Never start a role with `claude --agent`: it replaces the whole default system prompt. Commits, fixups, and the autosquash follow `.claude/rules/git-commits.md`, **History**.
*   Quick lane: `/quick <name>` (`.claude/commands/quick.md`) takes a surgical follow-up to a tested commit in one session, on a feature, release, or hotfix branch (`start-feature.ps1 <branch> -Quick`). It also runs inside an open `/spec` session. `commit-quick.ps1` makes its commits. A follow-up that is not surgical goes to `/spec`.

## Build and Test
The repo has three test areas: backend, frontend, and tooling (`.claude/`, `CLAUDE.md`, and `scripts/`). A change in one area needs only the full commands of that area.
*   **Backend area** (every path outside `frontend/`, `keycloak-theme/`, `.claude/`, `CLAUDE.md`, `scripts/`, `docs/`, `README.md`, and `.gitignore`; `docs/`, `README.md`, and `.gitignore` belong to no area and need no run): xUnit v3 on Microsoft Testing Platform (set in `global.json`). A full run is the build and two test commands. `--test-modules` runs the built files and does not build, so the build comes first. Run the integration command only when the unit command passes.
    *   Build: `dotnet build backend/HealthyFac.slnx`
    *   Agent build (quiet): `dotnet build backend/HealthyFac.slnx -v:q -nologo -clp:NoSummary`. Each project writes its diagnostics to `<project>.sarif` in its intermediate folder (`obj/<Configuration>/<TargetFramework>/`, e.g. `obj/Debug/net10.0/`). The Stop hook build writes it to `artifacts/claude-verify/obj/<project>/debug/`. The Stop hook and the run scripts print them as typed lines.
    *   Unit and architecture tests (no containers, default limit): `dotnet test --test-modules "backend/tests/**/bin/Debug/net10.0/HealthyFac.*.UnitTests.dll;backend/tests/**/bin/Debug/net10.0/HealthyFac.*.ArchitectureTests.dll"`
    *   Integration and API tests (containers, at most 4 projects at a time): `dotnet test --test-modules "backend/tests/**/bin/Debug/net10.0/HealthyFac.*.IntegrationTests.dll;backend/tests/**/bin/Debug/net10.0/HealthyFac.*.ApiTests.dll" --max-parallel-test-modules 4`
    *   Without `--max-parallel-test-modules`, `dotnet test` runs `Environment.ProcessorCount` test projects at a time. The unit command uses that default.
    *   One project: `dotnet test --project <project> --filter <VSTest filter>`.
    *   Affected tests: `pwsh .claude/run-tests.ps1 -Area <backend|frontend|tooling> [-Kind <unit|integration|all>]`, then one of `-Feature <names>`, `-Changed`, or `-Project <path> [-Filter <filter>]`. It builds, runs the tests of the selected features (the `Feature` traits of `test-features.json`), stores its result, and prints one `Affected run` line. `-Kind unit` needs no Docker. `-ShowResults` lists the stored results of the checkout.
        *   `pwsh .claude/run-tests.ps1 -Area backend -Kind unit -Changed`
        *   `pwsh .claude/run-tests.ps1 -Area backend -Kind integration -Feature Ingest,Drafts`
        *   `pwsh .claude/run-tests.ps1 -Area frontend -Changed`
        *   `pwsh .claude/run-tests.ps1 -Area tooling -Changed`
    *   Verification stage: `run-area.ps1` and `run-tests.ps1` first run the verification stage (format, one build, the warnings of the changed files, lint) and then the tests. A problem ends the run with `RUN FAILED <area>: verification failed (<count> problems)`. A run with `-Feature` or `-Project` is a filtered run: it ends with `Filtered run` and does not satisfy the handoff. `-NoFormat` skips the format step (the reviewer). The stored results are `result-<area>-<mode>.json` with the modes `full`, `affected`, `filtered`, and `verify`. `-ShowResults -Folder <feature folder>` prints which run each area needs.
*   **Frontend area** (`frontend/`, `keycloak-theme/`): `cd frontend && npm run lint && npx ng build && npx ng test --watch=false`. When `keycloak-theme/` changed, also `cd keycloak-theme && npm run lint && npm test`. `run-tests.ps1 -Area frontend` runs these two commands too when a `keycloak-theme/` path changed.
*   **Script tests:** after a change under `.claude/` or `scripts/`, run the test file of the changed script with `pwsh .claude/tests/run-pester.ps1 <test file>` (`-Name <filter>` selects tests by name). The test files are in `.claude/tests/`, `.claude/hooks/tests/`, and `scripts/tests/`, one per script, and each names its scripts in a `# Covers:` line. `pwsh .claude/run-tests.ps1 -Area tooling -Changed` runs the test files that cover the changed tool files once per cycle.

## Command Line Tools
Choose the tool by the task. No tool ranks above another.

| Task | Tool |
| --- | --- |
| Read one file, or make one exact change in one file | Read, Edit |
| Search literal text (a name, a string, a path, a log line) | Grep |
| Search code by its structure (C#, TypeScript, HTML) | `ast-grep` |
| Find files by name | Glob |
| Find files by type, change time, size, or depth | `fd` |
| Make the same replacement in 2 or more files | `sd`, then `git diff --stat` |
| Query JSON, YAML, or tabular data | `jq`, `yq`, `duckdb` |
| Run a one-liner or a scratch script | `bun` (`bun -e '<code>'` or `bun <file>.ts`); Python only for a library that Bun lacks: end the command with `# python-lib: <library>` |

Search rules. Grep is a regex over text: it matches comments and strings, and a line break or another spacing makes it miss.
1. Use Grep for literal text. Prefer the plain name to a clever regex.
2. A question about code structure in C#, TypeScript, or HTML uses `ast-grep`: every call of a method, every use of a pattern, a sweep for the same defect, the `Search:` bullet of a finding.
3. `ast-grep` has no PowerShell grammar. For a `.ps1` file, search the literal name with Grep, and prove a rule with a test.
4. Zero hits prove nothing alone. Before you write "no use" or "no other instance", confirm it with a second search of another form (the literal name, or `ast-grep`), and name both searches.
5. Never search JSON or YAML content with a regex: use `jq` or `yq`.
6. `sd` replaces every match without a check. Read `git diff --stat` after each `sd` call.

| Tool | Use it for | Example |
| --- | --- | --- |
| `fd` | Find files by name, extension, type, or change time. It follows `.gitignore`. | `fd -e ps1 run- .claude` |
| `jq` | Read or reshape JSON (run results, SARIF, `package.json`, `docker compose config --format json`). | `jq -r '.status' result.json` |
| `yq` | Read YAML, also TOML and XML (`docker-compose.yml`). | `yq '.services \| keys' docker-compose.yml` |
| `duckdb` | Count, group, or join CSV, JSON lines, or Parquet with SQL (logs, transcripts). | `duckdb -c "select status, count(*) from read_json_auto('r.jsonl') group by all"` |
| `sd` | Replace text in many files. For one file, use the Edit tool. | `sd 'old' 'new' a.txt b.txt` |
| `ast-grep` | Search code by its structure (C#, TypeScript, HTML), where a regex cannot. | `ast-grep run -p '$X.Result' -l csharp backend/src` |
| `bun` | A one-liner or a scratch script in TypeScript, when no tool above fits. | `bun -e 'console.log(1 + 1)'` |

The hook `.claude/hooks/prefer-cli-tools.ps1` denies `find`, `sed -i`, `perl -i`, and `python` when the substitute is installed. The repo tool scripts stay PowerShell 7. Bun is only for one-liners and scratch files. Never write a handoff file of a feature folder (the specification, plan.md, review.md) with one of these tools.

## Rules
`.claude/rules/` holds every rule, one file per rule, with its full text. That directory is the single source of truth.

*   `paths` is the only frontmatter field that Claude Code reads. A rule without `paths` loads at launch.
*   A scoped rule loads when Claude reads, writes, or edits a file that its paths match. It can arrive after the first write of a new file. Before you create a file in a path that you did not read yet, read its rule from the table.
*   Never import a rule body with `@`. Claude Code loads an imported file at launch, also from a scoped rule, so the scope is lost.
*   `backend-general` and `frontend-general` have no `paths` on purpose: no tool checks their rules, so they stay loaded at all times. Keep `frontend-general` short: it also loads in backend sessions.
*   Before you judge how Claude Code loads or uses a file (rules, imports, hooks, worktrees, memory), read the official docs (code.claude.com/docs).
*   No rule describes a layout that a tool applies (the JetBrains cleanup, Prettier, ESLint). A rule holds only what no tool applies.
*   `pwsh .claude/tests/run-pester.ps1 .claude/tests/rules.tests.ps1` checks the table, the frontmatter, and the imports.

| Rule | Paths |
| --- | --- |
| `agent-output` | always loaded |
| `agent-workflow` | always loaded |
| `backend-general` | always loaded |
| `frontend-general` | always loaded |
| `git-commits` | always loaded |
| `backend-packages` | `**/*.csproj`, `**/*.props` |
| `backend-domain` | `**/*.Domain/**` |
| `backend-application` | `**/*.Application/**` |
| `backend-infrastructure` | `**/*.Infrastructure/**` |
| `backend-web` | `**/*.Web/**` |
| `testing` | `backend/tests/**`, `**/*Tests/**`, `**/*Test/**` |
| `observability` | `backend/src/**`, `**/Observability/**`, `**/Tracing/**`, `**/Metrics/**`, `**/Logging/**` |
| `frontend-angular` | `frontend/**`, `keycloak-theme/**` |
| `container` | `**/Dockerfile*`, `**/.dockerignore`, `**/docker-compose*.yml`, `**/docker-compose*.yaml`, `docker/**` |

Claude Code matches the paths against the path relative to the repository root.

To add a rule: add `.claude/rules/<name>.md` with its `paths` frontmatter and its text, then add a row to the table.

## Rules Override Skills
Repository rules override plugin skills and their workflows. This includes the TDD, planning, and brainstorming skills. When a skill conflicts with a rule, follow the rule. When you dispatch a subagent, copy the rules that apply to its files into its prompt. The executor and the reviewer (`.claude/agents/`) are the exception: they load CLAUDE.md and the rules themselves, so their task messages carry no rule text.

## Verification Hook
The Stop and SubagentStop hooks (`.claude/hooks/verify-changed.ps1`) call the same verification stage as the run scripts, for the uncommitted files of each area (`backend`, `frontend`): they reformat the changed files, build the solution, and lint the web projects. Fix every reported item before you finish the turn.

*   The hooks skip an area whose tree has a stored verification result: after a run, or after a failure that an agent already got.
*   One verification of an area runs at a time in a checkout (a mutex per area; the cleanup takes the backend mutex), and one run of an area at a time (the run lock). Different areas never wait for each other.
*   `commit-cycle.ps1` and `commit-quick.ps1` refuse a commit without the passed run of each changed area.
*   The hooks check only the checkout (the main one or a worktree) that holds the hook script: the project root in which the session started. Git resolves it; the current folder of the session plays no part. Start each feature session in its feature worktree (`.claude/start-feature.ps1`), or the hooks never see its files.
*   The flow scripts (`tree-id.ps1`, `check-handoff.ps1`, `scripts/verify-stack.ps1`) act on the checkout that holds the script file too. Run the copy of the worktree that you work in.
*   The hooks do nothing when the turn changed no file, at the stop of the reviewer subagent (or a session with `HEALTHYFAC_SESSION_ROLE=reviewer`), and at a stop of the main session while the executor subagent runs: the executor verifies its own files.
*   The reviewer subagent writes only `review.md` outside the repo and scratch files, written with the `Write` tool, in the git-ignored `artifacts/claude-review/`: its `PreToolUse` hooks (`.claude/hooks/reviewer-write-scope.ps1`, `.claude/hooks/reviewer-shell-scope.ps1`) deny every other file and the known shell write forms. No hook checks what a scratch script does when it runs, so a write inside it reaches any file; `reviewer.md` forbids it.
*   In every session, the `PreToolUse` hook `.claude/hooks/handoff-write-guard.ps1` denies the known shell writes to spec.md, plan.md, and review.md.
*   Sessions that share one checkout share its changed files. The script headers explain the lock, the skips, and the guard against other writers. `.claude/hooks/tests/` checks them.
