# Workflow Without an Agent

This file explains the scripts and the conventions of HealthyFac for a person who works without Claude Code. `docs/setup.md` sets up the machine. `CLAUDE.md` and `.claude/rules/` hold the full rules. Each section names its source file, so you find the full text there.

Run every script with PowerShell 7 (`pwsh`) from any folder. A script acts on the checkout that holds the script file, not on the current folder.

## Scripts for a Person

### `start-feature.ps1`

Opens the Claude Code session of one branch in its own worktree: a `/spec` session, or a quick session with `-Quick`. Source: `.claude/start-feature.ps1`.

*   Purpose: the first argument is the branch name, used as written; the script adds no prefix. The folder name is the branch name without a leading `feature/`, with `-` for each `/`. It names the worktree `../HealthyFac-worktrees/<folder name>`, the feature folder, and the session (`<folder name>`, or `<folder name>-quick` for a quick session).
*   Parameters: `<branch>`; `-Quick` (a quick session, `/quick`); `-BaseBranch <ref>` (the start point of a new branch; `develop` without it, and with a note when git does not know `<ref>`); `-ReuseBranch` (the branch must exist, the session makes only new commits; needs `-Quick`); `-Resume` (open the session again); `-NoSession` (every step, no terminal tab); `-TerminalProfile`.
*   Examples: `pwsh .claude/start-feature.ps1 feature/late-fees`; `pwsh .claude/start-feature.ps1 feature/late-fees -Resume`; `pwsh .claude/start-feature.ps1 hotfix/0.9.1 -Quick -BaseBranch main`; `pwsh .claude/start-feature.ps1 release/0.9.1 -Quick -ReuseBranch`.
*   Look for: the lines `Created <branch> from <start point> (<SHA>).` and `Created the worktree ...`. Work without an agent needs only the worktree: `git worktree add` gives the same result.
*   A session of the older script has the name `<folder name>-spec`, and `claude --resume '<folder name>-spec'` opens it.

### `run-tests.ps1`

Runs the tests that a change affects. Source: `.claude/run-tests.ps1`.

*   Purpose: runs the verification stage (format, build or lint, diagnostics of the changed files), then the tests of the selected features, and stores the result.
*   Parameters: `-Area <backend|frontend|tooling>`; `-Kind <unit|integration|all>` (backend); one of `-Changed`, `-Feature <names>`, or `-Project <path> [-Filter <filter>]`; `-NoFormat` (skip the format step); `-ShowResults` (list the stored results).
*   Examples: `pwsh .claude/run-tests.ps1 -Area backend -Kind unit -Changed`; `pwsh .claude/run-tests.ps1 -Area backend -Kind integration -Feature Ingest,Drafts`; `pwsh .claude/run-tests.ps1 -ShowResults`.
*   Look for: the last line `Affected run <area>: tree <id>; ... -> passed` (`-Changed`) or `Filtered run <area>: ... -> passed` (`-Feature` and `-Project`), or `RUN FAILED <area>: ...` with the failing tests and the log paths. `-Kind unit` needs no Docker.

### `run-area.ps1`

Runs all tests of one area. Source: `.claude/run-area.ps1`.

*   Purpose: the full run of an area (verification stage, then every test command of the area). Run it before you merge a feature.
*   Parameters: `-Area <backend|frontend|tooling>`; `-NoFormat`; `-Base <ref>`.
*   Example: `pwsh .claude/run-area.ps1 -Area backend`.
*   Look for: the last line `Full run <area>: tree <id> ... -> passed`. Only one full run of an area runs at a time per checkout.

### `tree-id.ps1`

Prints one git tree ID of the working tree. Source: `.claude/tree-id.ps1`.

*   Purpose: two equal IDs mean the same file content. A stored test result belongs to its tree ID, so a later change makes it stale.
*   Parameters: `-Area <all|backend|frontend|tooling>`, `-Ref <commit>`.
*   Example: `pwsh .claude/tree-id.ps1 -Area backend`.
*   Look for: one 40-character ID.

### `format-changed.ps1`

Formats files like the verification stage. Source: `.claude/format-changed.ps1`.

*   Purpose: runs the JetBrains cleanup on C# files and Prettier on the files of the web projects.
*   Parameters: `-Repo <path>`, `-Files <path>[,<path>...]` (repository-relative).
*   Example: `pwsh .claude/format-changed.ps1 -Repo . -Files backend/src/Core/HealthyFac.Core.Domain/Machines/Machine.cs`.
*   Look for: no output, or one `Cleanup ...` line for each skipped cleanup or dropped result.

### `tests/run-pester.ps1`

Runs Pester test files of the tool scripts. Source: `.claude/tests/run-pester.ps1`.

*   Purpose: runs the test files of `.claude/` and `scripts/` with one configuration (Pester 6, short output).
*   Parameters: `<test file>[,<test file>...]`, `-Name <filter>`.
*   Examples: `pwsh .claude/tests/run-pester.ps1 .claude/tests/rules.tests.ps1`; `pwsh .claude/tests/run-pester.ps1 scripts/tests/verify-slots.tests.ps1 -Name '*slot*'`.
*   Look for: the line `Tests <file>: <n> passed, 0 failed`, and one `FAIL` line for each failed test.

### `scripts/verify-stack.ps1`

Starts an isolated copy of the whole stack for one worktree. Source: `scripts/verify-stack.ps1`, and `docs/setup.md`, **Verify Stacks**.

*   Purpose: checks the UI in a browser next to the dev stack and the stacks of other worktrees.
*   Parameters: the command `up`, `status`, `stop`, `reset`, or `down`; `-Slot <n>`; `-Simulator`; `-Telemetry`.
*   Examples: `pwsh scripts/verify-stack.ps1 up`; `pwsh scripts/verify-stack.ps1 reset`; `pwsh scripts/verify-stack.ps1 down`.
*   Look for: the printed URLs and the sign-in after `up`. Run `down` before you remove a worktree.

### `scripts/new-mailpit-cert.ps1`

Creates the Mailpit certificate files. Source: `scripts/new-mailpit-cert.ps1`, and `docker/certs/README.md`.

*   Purpose: Mailpit accepts SMTP only over implicit TLS. The script creates the missing certificate files with `mkcert` and changes nothing when they are complete.
*   Parameters: `-Directory <folder>`.
*   Example: `pwsh scripts/new-mailpit-cert.ps1`.
*   Look for: no error. `verify-stack.ps1 up` runs it for each slot.

## Sessions with an Agent

`start-feature.ps1` opens each Claude Code session of the repo. Choose the call by the work. Sources: `.claude/commands/spec.md` and `.claude/commands/quick.md`.

| Work | Call | Session |
| --- | --- | --- |
| A new feature | `pwsh .claude/start-feature.ps1 feature/<name>` | `/spec <name>`: the spec, the plan, the executor and reviewer cycles |
| A new feature from another branch | `pwsh .claude/start-feature.ps1 feature/<name> -BaseBranch <ref>` | `/spec <name>` |
| Open a session again | the same call with `-Resume` (add `-Quick` for a quick session) | the stored session |
| Follow-ups on a feature branch (QA) | `pwsh .claude/start-feature.ps1 feature/<name> -Quick` | `/quick <name>`, the session `<name>-quick` |
| Follow-ups on a shared release branch | `pwsh .claude/start-feature.ps1 release/<version> -Quick -ReuseBranch` | `/quick release-<version>`: only new commits |
| A hotfix | `pwsh .claude/start-feature.ps1 hotfix/<version> -Quick -BaseBranch main` | `/quick hotfix-<version>` |
| A bug fix with the full flow | `pwsh .claude/start-feature.ps1 bug/<name>` | `/spec bug-<name>` |

### Quick Follow-ups

A quick follow-up is a surgical change with a result that you can state before the edit. The session makes it itself, with no plan and no cycle.

1.  Start the lane. In a quick session, type the follow-ups. In an open `/spec` session, type `/quick <follow-ups>`, or a message with the word "quick", "inline", or "fix now". A remark without these words stays a note of the `/spec` session.
2.  Read the verdict line of each item: `quick - <reason>`, or `generic - <the condition that fails>`.
    *   The session makes a quick item at once: the edit, a failing test first for a behavior fix, the affected tests, a commit by `commit-quick.ps1`, and an entry in `quick-log.md` of the feature folder.
    *   The session does not make a generic item. It proposes plan steps, or a `/spec` session. Answer "quick anyway" to make the item.
3.  Say "review" when a batch of items is ready. One reviewer checks all items since the last review.
4.  Say "up" to start the verify slot for a check in the browser.

An item that corrects code of a commit of the branch is a fixup of that commit, and the script folds it. Any other item is a new commit. On a branch started with `-ReuseBranch`, each item is a new commit, because others share that history. Agents never push: the push and the pull request are yours.

## Flow Scripts of the Agents

A person seldom runs these scripts. The agents of `.claude/agents/` call them around a cycle of a feature.

*   `.claude/check-plan.ps1`: checks that each step of a plan holds its own facts and that the cycle has its sections.
*   `.claude/check-handoff.ps1`: the check before a review: ticked steps, proof lines, Deviations, file lists, and the stored test results.
*   `.claude/check-review-routing.ps1`: prints the one allowed next target for a `review.md`.
*   `.claude/next-review.ps1`: prints the next review task of a cycle: the full reviewer, the delta reviewer, a wait for open findings, or a skip of an unchanged tree. With `-Branch` it prints the branch review task: a full branch review, a review of the change since the approved tree (the `Branch reviewed:` line), or the delta reviewer for the fix round of branch findings.
*   `.claude/commit-cycle.ps1`: commits an approved cycle, one commit for each group of files, and folds the fixup commits.
*   `.claude/commit-helpers.ps1`: a helper file of the two commit scripts (the commit of a path set, the autosquash, and its checks).
*   `.claude/commit-quick.ps1`: commits one item of the quick lane as a new commit or as a fixup, and refuses a tree without a passed run of each changed area.
*   `.claude/plan-sections.ps1`: a helper file that `check-plan.ps1`, `check-handoff.ps1`, `commit-cycle.ps1`, `commit-quick.ps1`, and `run-tests.ps1` read. It reads one cycle of a plan.
*   `.claude/run-helpers.ps1`: a helper file of the run scripts (the stored run results, the run need of the areas, the run lock).
*   `scripts/agent-chrome.ps1`: starts a second Chrome with its own profile for the browser checks of the agents.

## What the Hooks Do on a Stop

Source: `.claude/hooks/verify-changed.ps1`, and `CLAUDE.md`, **Verification Hook**.

*   When Claude Code stops a turn, the hook formats the changed files, builds the backend, lints the web projects, and reports each warning or error in a changed file. It stores the result with the tree ID.
*   Without Claude Code, run the same stage with `pwsh .claude/run-tests.ps1 -Area <area> -Changed`. The stage runs first in every backend and frontend run of `run-tests.ps1` and `run-area.ps1`.
*   Other hooks guard the agents: they deny writes to the handoff files, limit the reviewer to read-only commands, and deny `find`, `sed -i`, and `python` (see **Command Line Tools** below).

## Conventions That No Editor Shows

### Test Categories

Source: `.claude/rules/testing.md`, `test-features.json`.

*   Every test carries one or more `[Feature(TestFeatures.<Name>)]` traits. `test-features.json` lists each feature with the code globs of the backend and the frontend. `run-tests.ps1 -Changed` selects the features whose globs match a changed path. A changed path that matches no glob selects every feature.
*   A test project folder ends in `UnitTests`, `ArchitectureTests`, `IntegrationTests`, or `ApiTests`. The suffix selects the command. Unit and architecture tests start no container. Integration and API tests start containers and need Docker.
*   A Pester test file has a line `# Covers: <path or glob>, ...`. `run-tests.ps1 -Area tooling -Changed` runs the test files whose `Covers` entries match a changed path.

### Areas

Source: `CLAUDE.md`, **Build and Test**.

*   The backend area holds every path outside `frontend/`, `keycloak-theme/`, `.claude/`, `CLAUDE.md`, `scripts/`, `docs/`, `README.md`, and `.gitignore`. The frontend area holds `frontend/` and `keycloak-theme/`. The tooling area holds `.claude/`, `CLAUDE.md`, and `scripts/`.
*   `docs/`, `README.md`, and `.gitignore` belong to no area and need no run.
*   A change in one area needs only the commands of that area.

### The Gate

Source: `.claude/hooks/area-verification.ps1`.

*   A warning in a changed file fails the run. The build writes its diagnostics to SARIF files, and the stage reads the diagnostics of the changed files. Fix the warning. Never suppress it (`.claude/rules/backend-general.md`, **No Suppressions**).

### Commits

Source: `.claude/rules/git-commits.md`.

*   Write each subject as `<type>(<category>): <message>`. The type is `feature` or `bug`. The category is `setup` (tooling and agent rules), `docs`, or the feature name. The message is short and lower case.
*   One category for each commit. Never add `Co-Authored-By` or another attribution line.
*   A fix of code from an earlier commit of the branch is a fixup: `git commit --fixup=<SHA>`. Fold the fixups with `git rebase --autosquash <base>` before the review.

### Rules, Analyzers, and Formatters

Source: `.claude/rules/`, `.editorconfig`, `backend/BannedSymbols*.txt`, `backend/HealthyFac.sln.DotSettings`.

*   `.claude/rules/` holds one file for each rule. `CLAUDE.md` lists the rules and their paths.
*   `.editorconfig` sets the severity of each analyzer rule. `backend/BannedSymbols.txt` and `backend/BannedSymbols.Reflection.txt` ban symbols: the build fails with `RS0030` when code uses one.
*   The JetBrains cleanup profile `HealthyFac` (`backend/HealthyFac.sln.DotSettings`) lays out C# code, sorts the usings, and orders the type members. Prettier formats the web projects, and ESLint lints them (`npm run lint`).

### Packages

Source: `.claude/rules/backend-packages.md`.

*   Manage every NuGet version in `backend/Directory.Packages.props` (central package management).
*   A new or upgraded package version is at least 7 days old.

### Command Line Tools

Source: `CLAUDE.md`, **Command Line Tools**, and `.claude/hooks/prefer-cli-tools.ps1`.

*   Search literal text with a text search, and code by its structure with `ast-grep`. Query data with `jq`, `yq`, and `duckdb`. Replace text in many files with `sd`, then read `git diff --stat`.
*   The hook `prefer-cli-tools.ps1` denies `find`, `sed -i`, `perl -i`, and `python` when `fd`, `sd`, and `bun` are installed. Python needs the marker `# python-lib: <library>` at the end of the command.
