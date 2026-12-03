# Browser Checks
The executor, the reviewer, the spec writer, and the quick lane (`.claude/commands/quick.md`) follow this file for every browser flow on a verify slot.
`check-handoff.ps1` checks the flow lines; `check-plan.ps1` checks the `Look:` lines.

## Agent Chrome
- Use only the agent Chrome: a second Chrome process with its own user data folder and switches
  (`scripts/agent-chrome.ps1`). The subagents use the browser of the main session.
- Before the first flow of a run, and after each screenshot timeout, run `pwsh scripts/agent-chrome.ps1 restore`. A
  minimized window draws nothing, so each screenshot times out, and the page still reports `visible`. A covered
  window and a dark display work.
- Exit 1 of `restore` (the agent Chrome does not run): the flows wait (**Errors**).

## Sizes
- `1280 x 600` and `1920 x 1080` are window sizes (`resize_window`). A maximized window ignores a resize: the page
  size (`innerWidth`, `innerHeight`) must change with it.
- A resize reaches only the active tab: take a screenshot of the tab first.
- After `restore` and after each `resize_window`, open a new tab for the flow: a tab that was open before keeps its old
  page size. Check that `innerWidth` and `innerHeight` follow the window size before the first screenshot. A page that
  does not follow is no pass.
- Never fake a size (a root `zoom`, a scaled frame, an emulated viewport).

## Looking
- A view passes only from a screenshot that worked. Take it at scale 1, and use `zoom` for a detail (a chip, a
  border, a radius). Numbers from a script (`getBoundingClientRect`) support a check, never replace the screenshot.
  Save no screenshot files.
- Check each view in light at 1280 x 600 and in dark at 1920 x 1080 (a flow that names other sizes gets those):
  - no clipped text, control, or tag;
  - the same height for the controls of one row;
  - the same corner radius for the same component;
  - no horizontal scroll and no overflow at 1280 x 600;
  - no overlay or tooltip clipped by its container;
  - readable in both themes, and distinct from its background;
  - the same look as the `Look:` reference of the step: open it (`git show develop:<file>`, or the named page on the
    slot) and compare the same component (gaps, radius, size, font, turn, color).

## Drags
- Drag with the `left_click_drag` action. It is a real mouse drag, so a layer on top blocks it as it blocks a user.
- A script may replace only what the action cannot do: a hold (a dwell), or a view during the drag. It sends the
  events to `document.elementFromPoint(x, y)` at the pointer point, never to an element that a selector found. Never
  replace a browser function (e.g., `setPointerCapture`).
- For the view during a drag (the preview, the shadow, the drop marker): send `mousedown` and `mousemove` to the
  element at the point, take a screenshot, then send `mouseup`.

## Keys, Uploads, and Users
- Press keys with the `key` action. A script key event does not reach a document listener (e.g., the Escape of
  `p-drawer`), so it proves nothing.
- Upload a file with the `file_upload` tool. It needs no OS dialog.
- Two users in one Chrome profile share the Keycloak cookie. Sign in the second user in an Incognito window.
- A flow that looks impossible is often a wrong order of steps. Read the code path before you accept a proxy check
  (e.g., a work order conflict needs an unsaved edit in tab B first).

## Screenshots to Keep
- An extension screenshot is a downscaled JPEG with the agent overlay. For a screenshot that I keep (e.g., a
  figure), start the agent Chrome with `--remote-debugging-port`, open a capture tab through CDP (`/json/new`,
  outside the agent tab group), set `Emulation.setDeviceMetricsOverride` 1600 x 900 scale 1, call
  `Page.bringToFront`, then `Page.captureScreenshot` (PNG).

## Flow Lines
- One line per flow under its step: `pass: <what you saw>; seen: <size> <theme>, ...` or
  `fail: <what you saw>`. A later round adds `round <R>: ...` lines.
- `seen:` names each size and theme with a screenshot that worked.
- A flow that did not run as written is no `pass`: another size, a script drag at a selector, a faked size, a replaced
  browser function, a timed-out screenshot, or "not checked". Write `fail` with the reason, or wait (**Errors**).

## Errors
- A transient error (a screenshot timeout, a slot that does not start, a tool call that times out, a flaky test):
  fix what you can (`restore`, `up`), then run the same command once more. Name it in the line (`retried: <what>`).
- Before a `BLOCKED` or a `WAITING` for the browser, triage in this order: (1) read `outerWidth`, `outerHeight`,
  `innerWidth`, and `innerHeight` on the page: a tiny outer size means a minimized window; an inner size that does not
  follow the window means a maximized window or an old tab; (2) run `pwsh scripts/agent-chrome.ps1 restore`; (3) open a
  new tab; (4) test on an app host (`https://app.s<n>.hfverify.test` or `https://app.healthyfac.test`): the extension
  has site access only to the HealthyFac hosts, so a page like example.com proves nothing; (5) check with
  `list_connected_browsers` that the agent Chrome is the browser in use. Write each step taken into the `retried:` part.
- It fails again, or the environment blocks the step (Docker down, no slot, the agent Chrome not reachable): the
  executor marks the browser check step `[!] ... WAITING: <error>; retried: <what>`. The cycle goes on, the executor
  tries the step again at the start of each run, and the last cycle commits only after its flows pass
  (`commit-cycle.ps1`). The reviewer reports `browser waiting` and files no finding for a waiting step with `retried:`.
  Never plan a deferred or manual-only browser check.
- A permission denial is no transient error. Never run the command in another form. Report it; the main session runs
  it.

## Executor
- Waiting browser checks: at the start of each run, try each `[!] ... WAITING:` browser check
  step of an earlier cycle again (`pwsh scripts/verify-stack.ps1 status`, `pwsh
  scripts/agent-chrome.ps1 status`). When the environment works, run its flows, write the
  flow lines, and tick it. A `fail` line marks it `[!] ... BLOCKED: <flow> failed`, and the
  report names it. A waiting browser check step does not stop the cycle: hand off with
  `READY FOR REVIEW: cycle C, browser waiting (<error>)`.
- Browser check: never skip or defer it. The sections **Agent Chrome**, **Sizes**,
  **Screenshots to Keep**, **Drags**, **Flow Lines**, and **Errors** of this file hold the agent Chrome, the sizes, the
  screenshots, the drags, the line form, and the retries.
  Before the handoff to the review:
  1. Start the isolated stack with `pwsh scripts/verify-stack.ps1 up` yourself. Never use
     the dev stack, and never run `docker compose down -v` on it.
  2. Run the flows of the browser check list in the agent Chrome, each in a new
     tab, signed in with the account that `up` prints. Check the look of each view.
     - First handoff of a cycle: run every flow.
     - A later handoff of the same cycle (a fix after a review): run only the flows that
       your changes since the last flow lines touch, each flow with a `fail` line, and
       the flow of each finding that you fixed. When a change is in shared code
       (`frontend/src/app/shared/`, `backend/src/Shared/`, a layout, a store feature), run
       every flow that uses it. When you cannot tell which flows a change touches, run
       every flow.
  3. Under the step, write one line per flow that you ran (**Flow Lines** of
     this file): what you saw (the console errors, the toast text, the request URL
     when it matters) and `seen:`. A later handoff adds its lines with the round and keeps
     the earlier lines, so every flow of the list has a line.
  4. A failed flow counts like a failing test: diagnose it with the console and the code,
     fix it within the plan, and run the flow again.
  5. Stop the stack with `pwsh scripts/verify-stack.ps1 stop`. It keeps the images, so the
     reviewer's `reset` and `up` rebuild only the changed images.
  If the script is missing, or the stack or the browser does not work after one retry
  (**Errors** of this file), mark the step `[!] ... WAITING: <error>; retried:
  <what>` (`executor.md`, **When a step is blocked**). Never tick it without the flow lines.

## Reviewer
- Browser scope (UI feature): never run every flow of the browser check list again. The
  executor ran the list, and you check its log. You run only the flows that the next two
  bullets name, in the agent Chrome; do not trust the executor's log for them. Follow
  the sections **Agent Chrome**, **Sizes**, **Screenshots to Keep**, **Drags**, and **Errors** of this file.
- For a UI feature in a later round of a cycle: run the flows of the open findings and a
  few edge flows of the views that the diff since `Reviewed tree:` touches, with their
  layout checks, on the slot (`up` starts a stopped slot with its data). The next bullet
  describes round 1.
- For a UI feature, round 1: the browser check list has a `pass` or `fail` line for every
  flow. A missing or partial log is a MAJOR [CODE] finding. Then start a clean isolated
  stack: run `pwsh scripts/verify-stack.ps1 reset`, then `up`, because data that earlier
  users left (moved cards, deleted rows, an old seed) changes the expected results. On the
  app page, run `localStorage.clear(); sessionStorage.clear(); location.reload()` with the
  JavaScript tool: it clears only the app origin, and the sign-in session stays. Then run
  only: the flows with a `fail` line in the executor's log, the flows of the open findings
  (checkpoint findings too), each flow with a drag, the views of each step with a `Look:`
  line, and a few edge flows outside the list (back navigation, an undo, a double click, a
  long input). The browser writes only to the isolated stack;
  this does not break the "no repo changes" rule. When the round is done, run
  `pwsh scripts/verify-stack.ps1 stop`: it frees the memory and keeps the data. `up`
  starts it again for Artur's test and the quick lane. Give the app URL and that `up` command in
  the report.
- Layout checks (UI feature): check each view of each flow that you run by **Looking** of
  this file. Each failure is a [CODE] finding with the flow, the size, and
  the theme. A view that differs from its `Look:` reference is a [CODE] finding; a step
  that changes a look without a `Look:` line, or with a look that Artur did not ask for,
  is a [SPEC] finding.
- A flow that you could not run as written after one retry (**Errors**) is no pass: name
  it in the report with the error. Never write a pass from a script measurement alone.
