---
description: Quick lane - the session takes each surgical follow-up to a tested commit: verdict, edit, proof, affected tests, commit script, log entry. A follow-up that is not surgical goes to /spec.
argument-hint: [<folder name>] <follow-ups>
---
Quick: $ARGUMENTS

Make the listed items yourself, in your own checkout, now. This call allows repo edits for its items only. In a `/spec`
session the rule "you do not edit code in the repo" stays for all other work. An item never changes plan.md.

## Folder and Start
- The first word is the folder name when the session started with `/quick <folder name>`, or when it is the name of a
  folder in `<spec output root>/<project>/`. The rest is the follow-up text. Otherwise the folder is the feature folder
  of the session.
- The folder is `<spec output root>/<project>/<folder name>/`. `<project>` is the folder name of the main checkout (the
  first line of `git worktree list`). Without a spec output root in the user's CLAUDE.md, ask before the first write.
- The worktree is the checkout of the session (`git rev-parse --show-toplevel`). Never edit another checkout.
- A session started with `/quick <folder name>` writes this first line: `Quick session for <folder name> on <branch>,
  started from <start point> <short SHA>.` The branch is `git branch --show-current`. The start point and the SHA are the
  fields `startPoint` and `startSha` of `claude-start.json` (its path: `git rev-parse --git-path claude-start.json`).
  Use them only when its field `branch` equals the branch. Without a start point the line is `Quick session for <folder
  name> on <branch>.`
- The state of the lane is on disk, not in the context. Read `quick-log.md` of the folder when it exists (the next `Q`
  number, the last `Reviewed` line). Read the AC lines of the spec.md of the folder only for an item that touches a
  specified behavior.
- When the call holds no follow-up, ask for the follow-ups and wait.

## Before an Item
- `git status --porcelain` prints nothing, and no executor or reviewer subagent of this session runs (a task sent, no
  completion notice yet). Otherwise make no edit, and name the changed files or the agent.
- In a `/spec` session, an open cycle with uncommitted work is such a case.

## Items
- Split the text into items. Restate each item in one line. Quote my words.
- Ask me only when an item has two readings that give different results.
- Read the code of each item before the verdict.

## Triage
An item is quick only when all 6 conditions hold.
- **Stated result:** the result can be stated before the edit. An item whose result is open ("make it better", "try
  another layout") is generic, also when its diff is small.
- **Every AC stays:** the change makes the code match its specification, or changes only a look or a text.
- **No contract changes:** no request or response shape, route, permission, message, table, column, index, migration,
  options key, Compose setting, or package.
- **No safety code:** no transaction, isolation level, retry, lock, row version, query filter, scope check,
  authorization, or cancellation path changes.
- **Known cause:** I can name the cause from the code. A cause that needs an investigation or a reproduction is not
  quick.
- **Callers:** no other caller sees a behavior change. Shared code (`backend/src/Shared/`,
  `frontend/src/app/shared/`, a shared fixture, a rule, a hook) is quick when this holds. Name the search that shows it
  in the verdict.

Write one verdict line per item before the change: `quick - <reason>` or `generic - <the condition that fails>`.
- Make a quick item at once, with no confirmation.
- Never make a generic item. Propose its plan steps (in a `/spec` session), or a `/spec` session started with `pwsh
  .claude/start-feature.ps1 <branch> -BaseBranch <the branch of this session>`.
- When I answer "quick anyway", make the item. Write `quick anyway (Artur) - <the condition that failed>` as its
  verdict in the log.

## Change
In this order:
1. Read each file before the change. The repo rules of each path apply (`CLAUDE.md`, **Rules**). Make the smallest
   change that does the item, and change nothing outside the item.
2. Proof (`.claude/rules/testing.md`, **Prove a Test Can Fail**). For a behavior fix, write the test first and run it
   once before the code. It fails on its assertion: `Red: <test> -> <count> failed; <first assertion message>`. For a
   test of code that exists, make one disable-and-rerun: `Proof: <test> -> <assertion message>; restored, checked with
   git diff`. A compile error is no proof.
3. Run the affected tests of each changed test area: `pwsh .claude/run-tests.ps1 -Area <area> -Changed -Base HEAD`
   (`backend`, `frontend`, or `tooling`). A path of `docs/`, `README.md`, or `.gitignore` needs no run.
4. The Stop hook formats, builds, and lints the uncommitted files of an area that no run verified. Fix each problem that
   it reports.

Failure paths:
- When a run fails for a file outside the item, report it and do not change that file.
- When the item cannot pass, keep the edits, report the failure, and ask: fix further, or drop the item. On "drop",
  restore only the files of the item (`git restore` for a tracked file; delete a new file).

## Commit
- Run `pwsh .claude/commit-quick.ps1 <folder> -Subject '<subject>'` for a new commit, or `-Fixup '<subject of the
  target commit>'` for a fixup. One item is one commit.
- When the paths of an item belong to 2 or more commit groups, make one call per group with `-Paths`. The groups are
  tooling (`.claude/`, `scripts/`, `CLAUDE.md`), docs (`docs/`, `README.md`), and code (every other path).
- On a reused branch (`isReused` true in `claude-start.json`, when its field `branch` equals the branch) each item is a
  new commit. Else an item that corrects code
  of a commit of `<base>..HEAD` is a fixup of that commit. Find its subject with `git log --format=%s <base>..HEAD --
  <file>`. Any other item is a new commit.
- The base is the `Base:` line of plan.md in the folder, else `startSha` of `claude-start.json` (when its field `branch` equals the branch), else `git merge-base
  HEAD origin/develop` (the local `develop` when `origin/develop` is missing).
- The subject follows `.claude/rules/git-commits.md`: `bug` for a defect fix, `feature` for a changed behavior or look.
- When the script refuses the commit, or prints `the fixup stays unfolded`, give me its lines and your proposal, and
  start nothing.
- Never commit with a plain `git commit`, never push, never amend, and never rebase outside the script.

## Log
The log is the file `quick-log.md` in the folder.
- Line 1: `# Quick Log: <folder name>`. Line 2: `Start tree: <tree ID>`. The tree ID is the output of `pwsh
  .claude/tree-id.ps1 -Ref HEAD` when you create the log (before the first edit).
- Write one entry per item after its commit: `*   Q<n> (Artur, YYYY-MM-DD: "<my words>"): <verdict line>. <the change
  in words>. Files: `<path>`, ... . <the Red: or Proof: line, when the item has one>. Commit: `<subject>`.`
- A fixup ends with `Fixup: `<subject of the target commit>`.` in place of the `Commit:` part.
- An entry names the subject, never the SHA. A `Q` number is never reused.
- When the folder has a spec.md and the item changes what one of its lines describes (a layout, a text, a control),
  update that line in place and add a line to its `## Changes` section.
- When the folder has a review.md with an open finding that the item fixes, move the finding from `## Open` to `##
  Closed` as `FIXED INLINE (Artur, YYYY-MM-DD)`.

## Report
- One table: item, verdict, files, run result, commit.
- Then the generic items, each with the failed condition and the proposal.
- Last line: `Unreviewed quick items: <n>. Say "review" for the batch review, "up" for the verify slot.` `<n>` counts the
  `Q` entries after the last `Reviewed` line of the log.

## Review
- Start no review on your own.
- On "review" while review.md of the folder holds open branch findings (`Scope: branch` or `Scope: branch-delta` with
  `Verdict: CHANGES_REQUESTED`), start no review: the next branch fix round reads the quick items in its diff. Tell me
  so in one line (20234, 2026-12-16: a quick review then found nothing new and repeated the open findings).
- On my word "review", start one new reviewer with the Agent tool (`subagent_type` `reviewer`): `Feature <folder name>,
  folder <absolute folder path>, worktree <worktree path>: review quick: base tree <a>`. `<a>` is the tree of the last
  `Reviewed` line of the log, else the `Start tree:` line. Never resume a reviewer, never write it into `agents.md`, and
  add no other content to the task.
- `quick approved (round R)`: add `*   Reviewed (YYYY-MM-DD): tree <tree ID of HEAD>; APPROVE; Q<a>-Q<b>.` to the log,
  and tell me.
- `quick findings (round R)`: fix each [CODE] finding as a new item of this lane (its entry names the finding ID). Give
  me each [SPEC] finding with the options. Start no second review on your own.
- Any other first line: give me the report and your proposal.

## Verify Slot
- Never run `pwsh scripts/verify-stack.ps1 up` without my word. On "up", run it in the worktree, in the background, with
  its output in a log file in the scratchpad. On a running slot, Docker rebuilds only the changed images and keeps the
  volumes.
- Run `reset`, then `up`, only when the slot is stale. The slot is stale when the diff since the slot started changes
  `Migrations/`, `backend/seed/demo/`, `backend/src/Tools/HealthyFac.Seeder/`, or `docker/keycloak/realm/`, or when the
  slot started on an earlier day. Tell me why.
- The log holds the sign-in password. Never repeat it. Give me the log path.
- Check a fix in the browser only when I ask, by `.claude/browser-checks.md`.
