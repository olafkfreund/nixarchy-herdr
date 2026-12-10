---
status: approved
issue: 39
spec: spec/2026-12-10-39-agent-explain.md
coders: {}   # no step is handed off: each step builds on the previous one in the same files, so the manager does them in one session
reviewers:
  - codex   # plan review (agent-team on, steps are not all light) and the diff review, read-only
tiers:
  1: standard   # new read-only subcommand with local and remote paths, a bounded jq parser over untrusted screen text, and regression cases
  2: standard   # new model state, per-run processes, a toggle and stale-result guards; node and headless QML regression cases
  3: standard   # a new block in the shared agent delegate (height, highlight, click area); ui-card regression checks
  4: light      # README, the key sheet and the manifest version; checked by the existing suites
  5: standard   # live checks in a disposable microVM; no code
---

# Plan: show why a classic herdr agent needs you

## Approved decisions (from the spec)

- **New command:** `bin/herdr-sessions [--host H] explain <session> <pane>`.
  - It is read-only.
  - Its arguments are validated as `cmd_focus` validates them.
  - It runs `herdr [--session <name>] agent explain --json <pane>`, through
    `bounded 4` locally or `ssh_run … 4` remotely.
- **Output:** one JSON line.

  ```json
  {"ok":true,"agent":…,"state":…,"rule":…,"region":…,"evidence":…,"note":…}
  ```

  - `evidence` is the matched rule's `evidence.region_preview`, with control
    characters other than newline dropped, cut to 8 lines and 600 characters,
    and `…` when cut.
  - `rule` and `region` come from `matched_rule`, or `""`.
  - `note` is `fallback_reason`, else `warning`, else `""`, cut to 200.
- **Errors**, in the usual `die` JSON:
  - herdr's own message;
  - "this herdr cannot explain agents (needs 0.9.5 or later)";
  - "timed out: explain";
  - "<host> is unreachable";
  - "unexpected output from herdr".
- **Demo mode:** a canned blocked answer, no call.
- **Model state per surface:** `explainKey`, `explainText`, `explainPending`,
  `explainGen`. It does not use a `HerdrActions` slot.
  - `w` toggles the block.
  - App rows and no agent do nothing.
  - Closing the panel, or the selection leaving that agent, hides it.
- **Card:** the `w` key, and a plain-text block under the agent row. There is
  no mouse button, and the footer line is unchanged.
- **Docs:** README and `bin/herdr-menu-keys`.
- **Rejected:**
  - explaining on each poll;
  - the `actionError` line;
  - a `HerdrActions` slot;
  - passing the full JSON on;
  - parsing the text form.

## Plan-level decisions (revised after Codex plan review r1)

- **R1. One process per run, never a shared one.**
  - Each request creates its own `Process` from a `Component`
    (`explainRunner`), with its `gen` and `key` fixed at creation.
  - A completion reports its **own** gen and key, so a late answer from run A
    can never be applied under run B.
  - A run stores its stdout and its exit, and completes only when both have
    arrived, in either order. A stop with neither is "could not start". This is
    the `HerdrActions.storeResult` / `startFailed` pattern
    (`HerdrActions.qml:89`–`:100`), including "exited already: not a failed
    start".
  - A finished or superseded run is stopped and destroyed.
- **R2. The selection is checked after every change.**
  - `syncExplain()` hides the block unless the agent under the cursor has key
    `explainKey`.
  - It runs from `onCursorChanged`, **and at the end of `rebuild()`**: a refresh
    can swap the agent at the same index without changing `cursor`.
  - Hiding bumps `explainGen`, so a pending run for the old key is dropped even
    if that key comes back later.
- **R3. Bounded capture in the script.**
  - stdout goes through
    `head -c $((EXPLAIN_BYTE_CAP + 1))` with `EXPLAIN_BYTE_CAP=262144`. The
    producer's status comes from `PIPESTATUS[0]`, the `snapshot_for` pattern
    (`bin/herdr-sessions:603`).
  - Over the cap gives "unexpected output from herdr".
  - stderr goes to a file in `RUN_DIR`, capped at 2048 bytes. It is used only to
    recognise an unknown subcommand, and is never shown, logged or returned.
- **R4. Strict parsing.**
  - The captured stdout goes through `jq -s`, and must be **exactly one JSON
    object**, else "unexpected output from herdr". That covers empty input, two
    objects, and an object followed by junk.
  - An object with `.error` gives `.error.message`, cut to 200, or "herdr could
    not explain that agent" when the message is missing.
  - `agent` and `state` must be non-empty strings, else "unexpected output from
    herdr".
  - A null `matched_rule` gives `rule = region = evidence = ""`, and the UI shows
    the state alone, with no ` · `.
  - A non-zero exit that is not a timeout, unreachable or unknown subcommand
    gives "herdr could not explain that agent".
- **R5. Handlers are thin, and their wiring is asserted.**
  - Each QML handler calls one named function: `syncExplain()`, `hideExplain()`,
    or the runner's completion.
  - The node tests exercise the functions, and source assertions check that each
    handler calls its function.
  - A new headless QML test with two real models exercises real signal delivery
    (step 2).
- **R6. Display.**
  - The block wraps the whole (already capped) text. It has no
    `maximumLineCount`, so nothing is clipped. At most 8 source lines and 600
    characters can wrap to more visual lines on a narrow card; that is accepted.
  - The row's click `MouseArea` and tint cover only the title lines, so a click
    on the explanation does not focus the pane.
  - The dropdown and the pinned card share the panel's model, so an explanation
    shown before pinning stays on the pinned card. That is intended: it is the
    same surface. The menu has its own model.

## Steps

1. **Script: `explain`.**
   - **`bin/herdr-sessions`:**
     - Add `EXPLAIN_BYTE_CAP=262144` beside `SNAPSHOT_BYTE_CAP`.
     - Add `cmd_explain` after `cmd_focus` (`:938`–`:970`):
       - argument checks as `cmd_focus`;
       - `run_dir_init` for the stderr file;
       - local: `bounded 4 "${cmd[@]}" </dev/null 2>"$err" | head -c …`.
         Local `focus` does not redirect stdin today; this must;
       - remote: `ssh_run "$(printf '%q ' "${cmd[@]}")" 4 </dev/null 2>"$err" |
         head -c …`;
       - status from `PIPESTATUS[0]`, and stderr capped by
         `head -c 2048 "$err"`;
       - classify in this order:
         1. timeout;
         2. remote exit 255 gives unreachable;
         3. an unknown subcommand: non-zero exit, and stderr matching
           `unrecognized subcommand|unexpected argument|Usage: herdr agent`;
         4. over the cap;
         5. R4 parsing.
     - **Dispatcher:** an `explain)` arm next to `focus)` (`:1535`). In demo mode
       it prints, without validating against a server:

       ```json
       {"ok":true,"agent":"claude","state":"blocked","rule":"permission_prompt",
        "region":"prompt_box_body",
        "evidence":"Allow edit to src/<b>x</b>.rs?\n1. Yes\n2. No","note":""}
       ```

       The markup-looking `<b>` is there on purpose, so the live check can see
       plain-text rendering. Otherwise it calls `cmd_explain "${1-}" "${2-}"`.
   - **`tests/herdr-sessions.sh`:**
     - **The fake herdr** gets an `"agent explain"` arm. It prints
       `$FAKE_EXPLAIN` to stdout, and `$FAKE_EXPLAIN_ERR` to stderr. It exits
       `${FAKE_EXPLAIN_RC:-0}`, and sleeps `${FAKE_EXPLAIN_SLEEP:-0}` first.
       `FAKE_EXPLAIN_BYTES` pads stdout, for the cap.
     - **The fake ssh** gets `FAKE_SSH_RC`: without `FAKE_SSH_RUN` it exits
       `${FAKE_SSH_RC:-0}`.
     - **Case 103, with checks for:**
       - a local success, with only the matched rule's preview, other rules'
         previews absent, and the fields;
       - a null `matched_rule` gives empty rule and evidence;
       - `--session` for a non-default session, none for `default`;
       - the local call's stdin is `/dev/null`. The fake logs `readlink
         /proc/$$/fd/0` when `FAKE_LOG_STDIN` is set;
       - remote success through `FAKE_SSH_RUN=1`;
       - remote unreachable with `FAKE_SSH_RC=255` gives "is unreachable";
       - remote empty output with exit 0 gives "unexpected output";
       - herdr's `{"error":{"message":…}}` gives the message, and a missing
         message gives the fallback;
       - the unknown subcommand: exit 2 with `unrecognized subcommand` on
         stderr;
       - valid JSON with stderr noise still succeeds, and the stderr text
         appears nowhere in the output;
       - empty stdout, two objects, and an object followed by junk each give
         "unexpected output";
       - an empty `agent`, and a numeric `state`, give "unexpected output";
       - an unclassified exit 3 gives "could not explain";
       - a timeout with `FAKE_EXPLAIN_SLEEP=6` gives "timed out", run under an
         outer `timeout 15`;
       - over the cap gives "unexpected output";
       - bad session and bad pane are refused, and `$FAKE_LOG` stays empty;
       - a control character is dropped (`\u001b[31m` removed, newline kept);
       - 9 lines cut to 8, and 700 characters cut to 600, with `…`;
       - demo: clear the log, run a local and a `--host` explain, and assert both
         are canned and the **whole log is empty**.

   → verify:

   ```bash
   bash tests/herdr-sessions.sh                                # 0 FAIL
   shellcheck bin/herdr-sessions tests/herdr-sessions.sh
   ```

   Traps:
   - `die` prints JSON on stdout and exits 0 (`:53`). The UI reads `ok`.
   - The fake herdr logs each argument on its own line. Match `explain` lines,
     not the literal `agent explain`.
   - The fleet-guard hook blocks backticks in `git commit -m`. Use `-F -`.

2. **Model** (`HerdrModel.qml`), plus node and headless tests.
   - **Properties:** `explainKey: ""`, `explainText: ""`,
     `explainPending: false`, `explainGen: 0`, and `property var explainRun:
     null` (the current run).
   - **`Component { id: explainRunner; Process { … } }`.** Each run is created
     with:
     - `property int gen`, `property string key`, `out`, `code`, `gotOut`,
       `gotExit`;
     - a `StdioCollector` whose `onStreamFinished` stores `"out"`;
     - `onExited` stores `"exit"`;
     - `onRunningChanged: if (!running) root.explainStartFailed(this)`.

     Each of these calls `root.explainStore(run, which, value)` or
     `root.explainStartFailed(run)`. When both results are in, they call
     `root.applyExplain(run.out, run.gen, run.key)` and then
     `root.endExplainRun(run)`.
   - **`requestExplain()`:**
     - It uses `sessionAt(cursor)` and `agentAt(cursor)` (`:529`, `:534`).
     - It refuses an app row, a missing agent, and anything failing
       `validName` or `validPane` (`:194`, `:200`).
     - The same key as `explainKey` calls `hideExplain()` (toggle).
     - Otherwise it calls `hideExplain()`, then:
       - `explainGen++`, `explainKey = key`;
       - `explainText = "explaining…"`, `explainPending = true`;
       - `explainRun = explainRunner.createObject(root, {gen, key, command})`
         and `explainRun.running = true`.

       The command is `[script, (--host, h), "explain", name, pane]`.
   - **`applyExplain(text, gen, key)`:**
     - It applies only if `gen === explainGen && key === explainKey`.
     - Success gives `state` and, when a rule is set, ` · <rule>`. Then
       `evidence` and `note` follow on their own lines when non-empty.
     - `ok: false` gives `error`. Text that won't parse gives "unexpected output
       from herdr-sessions".
     - It sets `explainPending = false`, then calls `activeCard.showRow` for the
       cursor row, when there is an `activeCard`.
   - **`hideExplain()`:**
     - `explainGen++`, then clear the key, text and pending flag;
     - stop and destroy `explainRun` (set `running = false`, then
       `destroy()`), and set it to `null`.
   - **`endExplainRun(run)`:** destroy that run. Clear `explainRun` if it is
     that run.
   - **`syncExplain()`:** if `explainKey !== ""`, and the agent under the cursor
     (classic, with its key) is not `explainKey`, call `hideExplain()`.
   - **Wiring, one call each (R5):**
     - `onCursorChanged: syncExplain()`;
     - `syncExplain()` as the last statement of `rebuild()` (`:276`–`:315`);
     - `hideExplain()` in the closing branch of `onOpenedChanged` (`:1016`);
     - `hideExplain()` in `Component.onDestruction`.
   - **Node** (`tests/session-actions.cjs`):
     - The new functions go in the loaded list. `explainRunner` is a fake
       `createObject` that records the runs.
     - Cases:
       - local and remote commands;
       - the toggle;
       - app row and no agent do nothing;
       - A → B, then A's late out and exit in both orders: A is not applied, B
         is;
       - exit before stdout completes normally;
       - a stop with neither is "could not start";
       - success with a rule, success without a rule (no ` · `), an error, and
         bad output;
       - `syncExplain` keeps the block on a re-sort that keeps the key;
       - `syncExplain` hides it on a same-index swap A → B (cursor unchanged);
       - a late result for A after A → B → A is dropped (the gen moved);
       - `hideExplain` destroys the run;
       - a `rebuild()` with no request creates no run.
     - **Source assertions:**
       - `onCursorChanged` calls `syncExplain()`;
       - `rebuild` ends with `syncExplain()`;
       - the closing branch and `onDestruction` call `hideExplain()`;
       - the runner's handlers pass the run's own `gen` and `key`.
   - **Headless QML:** a new `tests/explain.qml` and `tests/explain.sh`, modelled
     on `tests/shared-store.sh`.
     - The stub script answers `list` with one classic session holding two
       agents, `p1` and `p2`.
     - It answers `explain` after a delay: `p1` sleeps 1.5 s, `p2` answers at
       once. Every `explain` call is logged.
     - Two real `HerdrModel`s run (a bar and a menu). The test checks:
       - polling for 3 s with no request starts zero `explain` calls;
       - on model A, `requestExplain` on `p1`, then the cursor to `p2` and
         `requestExplain`: A shows `p2`'s text, and still shows it after `p1`'s
         late answer would have arrived;
       - model B's `explainKey` stays `""` throughout;
       - closing A clears it.

   → verify:

   ```bash
   for f in tests/*.cjs; do node "$f"; done
   bash tests/qml-load.sh                                      # PASS, not SKIP
   bash tests/explain.sh
   ```

   Traps:
   - The node extractor needs `  function name(...) {` … `\n  }` at two-space
     indent.
   - `opened` is read-only: it follows `host.opened`. Drive it through stub host
     objects in QML, as `shared-store.qml` does.
   - The test `FileView`s must watch their files (`watchChanges` plus
     `onFileChanged: reload()`). A `reload()` per tick returned stale text in
     #30.
   - Never put explain state into `HerdrStore`: it is per surface (#30 P2).

3. **Card** (`Card.qml`).
   - **Key:** at `:122`, next to `t === "i"`, add `else if (t === "w")
     panel.requestExplain()`.
   - **`agentRow`** (`:481`):
     - Add `readonly property bool explained: panel.explainKey !== "" &&
       panel.agentKey(row.modelData, modelData.pane) === panel.explainKey`.
     - Add `readonly property real baseHeight`, which is today's height
       expression.
     - `height: baseHeight + (explained ? explainBlock.implicitHeight +
       Style.space(2) : 0)`.
     - The tint `Rectangle`: replace `anchors.fill: parent` with top, left and
       right anchors and `height: agentRow.baseHeight`.
     - The click `MouseArea` (`agentMouse`, `:659`): limit it to `baseHeight` in
       the same way.
     - `Text { id: explainBlock }`: below the title lines, `visible: explained`,
       `textFormat: Text.PlainText`, `wrapMode: Text.Wrap`, no
       `maximumLineCount`. It uses the dim sub-line colour and size, and the
       mono family the menu's reply uses.
     - `Accessible.description: explained ? panel.explainText : ""`.
   - **`tests/ui-card.cjs` asserts:**
     - the `w` key wiring;
     - `Text.PlainText`, and no `maximumLineCount`, on `explainBlock`;
     - `explainBlock` sits inside `agentRow`, with `visible: … explained`;
     - the tint and `agentMouse` heights use `baseHeight`;
     - `Accessible.description` is bound.

   → verify: the node suites, `bash tests/qml-load.sh`, and
   `bash tests/explain.sh`.

   Traps:
   - `Card.qml` is shared by the dropdown, the pinned card and the menu.
   - `showRow` aligns a tall row to its top. That is fine, because the block
     sits under the title.

4. **Docs and version.**
   - `README.md`: in the key table, beside `i`, add `w`, "why this agent is in
     its state (herdr agent explain); press again to hide. Classic herdr agents
     only."
   - `bin/herdr-menu-keys`: the same line.
   - `manifest.json`: `1.6.0`.

   → verify: the full suite (Tests below).

5. **Live checks** (disposable microVM, `nixarchy-desktop`, branch plugin, with
   the host's `hc` linked as in #30):
   - **Demo on:**
     - `w` in the dropdown, the pinned card and the menu shows the canned
       blocked block;
     - `<b>x</b>` appears literally;
     - with text size 1.6 and a narrow card, the block wraps, is not clipped,
       and the row's tint covers only the title lines;
     - a click on the block does not focus anything;
     - `w` again hides it, and so does moving the cursor;
     - the menu height stays within its budget.
   - **Demo off:** `w` on a herdr pane in the VM shows herdr's own answer or
     error. The shell log has no herdr warnings.
   - **Pending unless it can run:** a real blocked agent. The spec's p620 capture
     was of an idle agent, so the blocked case stays pending until it is
     observed.

   Record the results under Implementation notes. Stop and remove the VM.

   → verify: every item is recorded with its evidence, and pending items are
   labelled.

## Tests

```bash
bash tests/herdr-sessions.sh
shellcheck bin/herdr-sessions bin/herdr-menu-keys tests/*.sh
for f in tests/*.cjs; do node "$f" || exit 1; done
bash tests/qml-load.sh
for t in app-subscription text-scale unload shared-store explain; do bash tests/$t.sh; done
```

All green, plus the step 5 live record. CI runs the shell, shellcheck and node
parts. The Quickshell runners run locally.

## Rollback

Revert the PR. The feature is additive: a new subcommand, new model state and a
new key. Nothing existing changes behaviour.

## Implementation notes

- **Step 1 deviation:** herdr 0.9.5 writes its error object to **stderr** and
  exits 1, e.g. `{"error":{"code":"agent_not_found","message":"agent target
  w4:x9 not found"}}`. The spec assumed stdout with exit 0, because the earlier
  probe merged the two streams with `2>&1`.
  - On a non-zero exit, `cmd_explain` now passes the capped stderr (2048
    bytes) through the same jq program. Only `.error.message` is used, cleaned
    and cut to 200 characters.
  - Nothing else from stderr is shown. Case 103 checks this: "stderr never
    shown" for noise on success and for an unclassified exit.
  - The fake herdr writes `FAKE_EXPLAIN_ERR` to stderr to match.
- **Step 1 check:** case 103 passed 32 of 32, and `shellcheck` is clean.
  Checked live on p620: an unknown pane gives "agent target w4:x9 not found",
  and an idle Claude pane gives `live_prompt_box` with evidence `❯`.

- **Step 2 check:** `session-actions.cjs` passes its new explain cases;
  `bash tests/explain.sh` passes in three phases; `qml-load` passes; the four
  other headless tests pass.
  - A mutation run confirms the late-answer test bites: without the gen check
    and the `done` check, the "first run is dropped" assertion fails.
  - `ui-model.cjs` counted three `showRow(…sessionIndex, …agentIndex)` calls.
    `applyExplain` adds a fourth on purpose, so the count is now 4.
  - Deviation in the headless test: hiding a run stops its process, so p1's
    late answer never really arrives. The test waits until p1 is running
    (400 ms), then moves the cursor. It checks that stopping the run lands
    nothing on p2: no "could not start", no p1 text.

- **Step 4:** the full Tests block is green. `herdr-sessions.sh` has 262 ok
  and 0 FAIL. `shellcheck` is clean. All node suites pass. `qml-load` passes.
  `app-subscription`, `text-scale`, `unload`, `shared-store` and `explain`
  pass.
- **Step 5, live in a disposable microVM:**
  - **Setup:** `nixarchy-desktop`, herdr 0.9.5, and the branch plugin 1.6.0
    from the working tree. The VM was removed afterwards.
  - **Passed, demo on, menu:**
    - `w` on the blocked Migration agent shows `blocked · permission_prompt`
      and the evidence under the row;
    - `<b>x</b>` appears literally (plain text);
    - the red tint covers only the title lines, and the menu grew to fit
      within its budget;
    - `w` again hides it.
  - **Passed, demo off:** `herdr-sessions explain default w1:p1` against a real
    headless `herdr server` returns herdr's own "agent target w1:p1 not found"
    (the stderr path). The shell log has no herdr warnings.
  - **Observed, not caused by #39:** in the VM the pointer sits fixed at
    640,400, and `hyprctl dispatch movecursor` does not move it. After `w` then
    Down, the block hid, but the shrinking menu moved the Migration row back
    under the pointer, and its hover took the cursor back. Any change in the
    menu's height does this with a pointer resting over it. It could not be
    isolated in the VM. Proposed as its own issue: hover should follow pointer
    motion only.
  - **Pending:**
    - the dropdown and the pinned card, which have the same Card delegate (its
      `ui-card` checks pass), and a narrow card at text size 1.6;
    - a click on the block, and the keyboard-only cursor move;
    - a real blocked classic agent: the VM has no coding agent, and a plain
      `herdr server` pane is not an agent.

- **Fixes after codex diff r1:**
  - **Click and hover:** an `explainMouse` covers the block. It takes the click
    and keeps the hover on the same agent, so the session's `rowMouse` neither
    opens the session nor moves the cursor to its first agent.
  - **Capture:**
    - stderr goes through `exec {efd}> >(head -c 2048 > err; cat > /dev/null)`.
      Only the first 2 KiB is kept while herdr runs, and the rest is drained,
      so a noisy herdr can neither fill the disk nor die on a closed pipe.
    - stdout goes to a file, and the cap is checked with `wc -c`: a
      substitution drops trailing newlines.
    - The wait for the stderr reader is bounded to 1 s.
  - **Cuts:** a cut now counts its `…` inside the limit (600 and 200).
    `agent` and `state` must be non-empty *after* cleaning.
  - **Recorded output rules:**
    - `agent` and `state` are cut to 60 characters, `rule` and `region` to 120;
    - trailing whitespace is stripped from the evidence before the 8-line cut;
    - the key sheet line now says "classic herdr agent".
  - **New case-103 checks:**
    - the note cut to 200;
    - a state that cleans to nothing;
    - trailing newlines counting toward the cap;
    - 3 MB of stderr, which still answers.
  - The fake herdr gets `FAKE_EXPLAIN_NL` and `FAKE_EXPLAIN_ERR_BYTES`: an
    environment string over 128 KiB cannot be passed to exec.

## Review triage

- codex plan r1: 7 findings, verdict NOT READY (model not reported; agent-mcp CLI run; worktree unchanged before and after)
- codex plan r1 F1 [blocker] a late answer from run A could be shown under run B, because the shared process's gen is read at completion => fixed: R1, one process per run, with gen and key fixed at creation and stdout and exit gathered as in HerdrActions; node A→B with late A in both orders, and a headless two-agent test
- codex plan r1 F2 a refresh can swap the agent at the same cursor index without firing onCursorChanged => fixed: R2, `syncExplain()` at the end of `rebuild()` and on cursor change; hiding bumps the gen; node same-index swap and A→B→A cases
- codex plan r1 F3 capture unbounded before jq; stderr unbounded and undefined => fixed: R3, a 256 KiB stdout cap with `PIPESTATUS`, and stderr in a capped file used only for classification, never shown; cases for over-cap output and stderr noise
- codex plan r1 F4 `jq -c` accepts empty input, two objects, or an object then junk; no type checks; dangling ` · `; unclassified exit => fixed: R4, `jq -s` with exactly one object, type checks, a null `matched_rule` shows the state alone, and a fallback message; cases for each
- codex plan r1 F5 the unreachable case could not reach exit 255; the demo log check could miss calls; timeout tests had no outer bound => fixed: `FAKE_SSH_RC`, the demo asserts a wholly empty log, and an outer `timeout 15`
- codex plan r1 F6 node tests do not run QML handlers => fixed: R5, thin handlers with source assertions, plus a headless `tests/explain.qml` with two real models (no poll-started runs, late A dropped, the other model untouched, close clears)
- codex plan r1 F7 the 8 vs 10 line cap; clipping; the MouseArea over the block; layout checks => fixed: R6, no `maximumLineCount`, and the tint and click area limited to `baseHeight`; the live check covers a narrow card at 1.6, markup-looking evidence, and the pinned card and the menu
- codex plan r1 claim: both focus paths redirect stdin => refuted by codex, confirmed by me (only ssh, `:952`); the plan now requires `</dev/null` locally and tests it
- codex plan r1 claim: the p620 capture covers the blocked case => refuted: it was idle; the blocked case stays pending until observed
- codex diff r1: 6 findings, verdict NOT READY (model not reported; agent-mcp CLI run in a detached worktree; worktree unchanged before and after)
- codex diff r1 F1 the session's `rowMouse` under the explanation opens the session on a click and moves the cursor on hover => fixed: `explainMouse` over the block, plus ui-card checks. A live click is pending: the VM has no pointer device
- codex diff r1 F2 stderr is written to disk without a cap while herdr runs => fixed: stderr goes through a `head -c 2048` process substitution that drains the rest, plus a 3 MB stderr case
- codex diff r1 F3 the cap is measured after the substitution drops trailing newlines (reproduced by me: 300 KB measured as 28 bytes) => fixed: stdout goes to a file and is checked with `wc -c`, plus a trailing-newline case
- codex diff r1 F4 live checks incomplete (dropdown, pinned card, text size 1.6, click, keyboard-only, `w` on a real pane) => deferred: the VM has no pointer device and no coding agent. The owner checks these after deploy; listed as pending in the step 5 notes
- codex diff r1 F5 cuts give 601 and 201 characters; `state` is validated before cleaning, so a bell-only state passed => fixed: the `…` counts inside the cut, and the fields are validated after cleaning, plus cases
- codex diff r1 F6 the metadata cuts and the evidence whitespace strip were not recorded; the key sheet lacked "classic" => fixed: recorded above; the key sheet line now says "classic herdr agent"
- codex diff r1 claim: the headless test delivers a late answer => refuted, as the reviewer said: the PASS message now says the superseded run is stopped and lands nothing
