---
status: draft
issue: 39
spec: spec/2026-12-10-39-agent-explain.md
coders: {}   # no step is handed off: each step builds on the previous one in the same files, so the manager does them in one session
reviewers:
  - codex   # plan review (agent-team on, steps are not all light) and the diff review, read-only
tiers:
  1: standard   # new read-only subcommand with local and remote paths, a jq parser over untrusted screen text, and regression cases
  2: standard   # new model state, a process, a toggle and a stale-result guard; node regression cases
  3: standard   # a new block in the shared agent delegate (height and highlight); a ui-card regression check
  4: light      # README, the key sheet and the manifest version; checked by the existing suites
  5: standard   # live checks in a disposable microVM; no code
---

# Plan: show why a classic herdr agent needs you

## Approved decisions (from the spec)

- **New command:** `bin/herdr-sessions [--host H] explain <session> <pane>`.
  - It is read-only.
  - Its arguments are validated as `cmd_focus` validates them.
  - It runs `herdr [--session <name>] agent explain --json <pane>`, through
    `bounded 4` locally or `ssh_run … 4` remotely, with stdin `</dev/null`.
- **Output:**

  ```json
  {"ok":true,"agent":…,"state":…,"rule":…,"region":…,"evidence":…,"note":…}
  ```

  - `evidence` is the **matched rule's** `evidence.region_preview` from
    `evaluated_rules`, with control characters other than newline dropped, cut
    to 8 lines and 600 characters, and `…` when cut.
  - `rule` and `region` come from `matched_rule`, or `""`.
  - `note` is `fallback_reason`, else `warning`, else `""`, cut to 200.
  - All cutting happens in `jq`.
- **Errors**, in the usual `die` JSON:
  - herdr's `{"error":{"message"}}`, cut to 200;
  - "this herdr cannot explain agents (needs 0.9.5 or later)";
  - "timed out: explain";
  - "<host> is unreachable";
  - "unexpected output from herdr".
- **Demo mode:** a canned blocked "permission" answer, no call.
- **Model state per surface:** `explainKey`, `explainText`, `explainPending`,
  `explainGen`.
  - The process is `explainProc`, one per model. It does not use a
    `HerdrActions` slot.
  - `requestExplain()` works on the agent under the cursor:
    - app rows and no agent do nothing;
    - the same key toggles the block off;
    - a new request stops a running one, and `explainGen` drops its answer.
  - Closing the panel, or the cursor leaving that agent, hides the block.
    A rebuild keeping the same key keeps it.
- **Card:** the `w` key calls `panel.requestExplain()`. The agent delegate shows
  a plain-text block (`Text.PlainText`) under the row. Its text is small, dim,
  mono and wrapped. There is no mouse button. The footer line is unchanged.
- **Docs:** README and `bin/herdr-menu-keys` get a `w` line ("classic herdr
  only").
- **Rejected:**
  - explaining on each poll;
  - showing it in the `actionError` line;
  - a `HerdrActions` slot;
  - passing the full JSON on;
  - parsing the text form.

## Steps

1. **Script: `explain`.**
   - **`bin/herdr-sessions`:**
     - Add `cmd_explain` after `cmd_focus` (`:938`–`:970`), with the same
       argument checks and the same local/remote split. The remote command is
       quoted with `printf '%q '` exactly as in `cmd_focus`.
     - Capture stdout, and on failure stderr too (the unknown-subcommand
       check). Keep the exit code.
     - Parse with `jq -c`. An `.error.message` dies with it. JSON without
       `.agent` or `.state` dies with "unexpected output from herdr".
   - **Dispatcher:** add an `explain)` arm next to `focus)` (`:1535`). In demo
     mode it prints:

     ```json
     {"ok":true,"agent":"claude","state":"blocked","rule":"permission_prompt",
      "region":"prompt_box_body",
      "evidence":"Allow edit to src/x.rs?\n1. Yes\n2. No","note":""}
     ```

     Otherwise it calls `cmd_explain "${1-}" "${2-}"`.
   - **`tests/herdr-sessions.sh`:**
     - The fake herdr gets an `"agent explain"` arm (beside `"agent focus"`,
       `:85`). It prints `$FAKE_EXPLAIN` (a JSON body). With
       `FAKE_EXPLAIN_RC=2` and `FAKE_EXPLAIN_ERR` it prints that to stderr and
       exits 2. `FAKE_EXPLAIN_SLEEP` lets a timeout be tested.
     - New case 103, with checks for:
       - a local success with only the matched rule's preview, the fields and
         `""` defaults;
       - `--session` for a non-default session, and none for `default`;
       - remote through `FAKE_SSH_RUN=1`, plus the unreachable path (the fake
         ssh without `FAKE_SSH_RUN` exits 0 with no output, which is
         "unexpected output");
       - herdr's error message;
       - the unknown subcommand;
       - a timeout;
       - bad session and bad pane refused, with no herdr call in `$FAKE_LOG`;
       - a control character dropped;
       - 8 lines, 600 characters and `…`;
       - demo mode answering with no `agent explain` in `$FAKE_LOG`.

   → verify: `bash tests/herdr-sessions.sh` (0 FAIL), and
   `shellcheck bin/herdr-sessions tests/herdr-sessions.sh`.

   Traps:
   - `die` prints JSON on stdout and **exits 0** (`:53`). The UI reads `ok`,
     never the exit code. Check that the new arm keeps every output a single
     JSON line.
   - The fleet-guard hook blocks backticks in `git commit -m`. Commit with
     `-F -`.

2. **Model.** In `HerdrModel.qml`:
   - **Properties:** `explainKey: ""`, `explainText: ""`,
     `explainPending: false`, `explainGen: 0`.
   - **`requestExplain()`:**
     - It uses `sessionAt(cursor)` and `agentAt(cursor)` (`:529`, `:534`).
     - It refuses an app row or a missing agent, and anything failing
       `validName(session.name)` or `validPane(agent.pane)`.
     - If `agentKey(session, agent.pane) === explainKey`, it clears and returns.
     - Otherwise:
       - it stops `explainProc` if it is running;
       - it bumps `explainGen` and sets the key;
       - it sets `explainText = "explaining…"` and `explainPending = true`;
       - it sets the command to `[script, (--host, h), "explain", name, pane]`,
         sets `explainProc.gen`, and starts the process.
   - **`applyExplain(text, gen)`:**
     - It drops the answer unless `gen === explainGen` and `explainKey !== ""`.
     - It parses the text. `ok` gives `state + " · " + rule`, then `evidence`
       and `note` on their own lines, skipping empty ones. Otherwise it shows
       the `error`. Text that won't parse shows "unexpected output from
       herdr-sessions".
     - It ends with `explainPending = false`.
   - **`hideExplain()`:** bumps `explainGen`, clears the key, text and pending
     flag, and stops the process.
   - **Wiring:**
     - `onCursorChanged` hides the block unless the agent now under the cursor
       has the same key.
     - `onOpenedChanged` (`:1016`, the closing branch) calls `hideExplain()`.
   - **`Process { id: explainProc; property int gen }`:**
     - a `StdioCollector`, whose `onStreamFinished` calls
       `root.applyExplain(text, explainProc.gen)`;
     - `onRunningChanged`: if it stopped with no output for a current gen, show
       "could not start herdr-sessions".
   - **Node tests** (`tests/session-actions.cjs`; add the new functions to the
     loaded list):
     - local and remote commands;
     - the toggle;
     - app row and no row do nothing;
     - stale gen dropped;
     - success text, error text and bad output;
     - closing hides it;
     - the cursor moving to another agent hides it, and a re-sort keeping the
       key keeps it.

   → verify: `for f in tests/*.cjs; do node "$f"; done` and
   `bash tests/qml-load.sh`.

   Traps:
   - The node extractor needs each function as `  function name(...) {` …
     `\n  }` at two-space indent.
   - Read-only `opened` follows `host.opened`. Don't write it in tests; drive it
     the way the existing cases do.
   - Never put `explainKey` into `HerdrStore`: this is per-surface state
     (#30 P2).

3. **Card.** In `Card.qml`:
   - **Key:** at `:122`, next to `t === "i"`, add `else if (t === "w")
     panel.requestExplain()`.
   - **Agent delegate** (`agentRow`, `:481`):
     - Add `readonly property bool explained: panel.explainKey !== "" &&
       panel.agentKey(row.modelData, modelData.pane) === panel.explainKey`.
     - Add a `Text { id: explainBlock }` placed under the title lines. It is
       visible when `explained`, uses `textFormat: Text.PlainText`, wraps, and
       has `maximumLineCount: 10`. Its colour and font are the ones the dim
       sub-lines use, in the mono family the menu's reply uses.
     - Add its height to the row's `height`. Keep the tint `Rectangle` the
       height of the row without the block, so the highlight still marks the
       row.
     - Add the explanation to `Accessible.description` when shown.
   - **`showRow`:** after the block appears, `showRow` (`:68`) for that row keeps
     it in view. Call it from the model's success and error paths through
     `activeCard`, as the cursor already does.
   - **`tests/ui-card.cjs`:** assert:
     - the `w` key wiring;
     - `Text.PlainText` on `explainBlock`;
     - the block is inside `agentRow`, and its visibility is bound to
       `explained`.

   → verify: the node suites and `bash tests/qml-load.sh`.

   Traps:
   - `Card.qml` is shared by the dropdown, the pinned card and the menu, so all
     three get the block.
   - The tint `Rectangle` uses `anchors.fill: parent` today. Change it to top,
     left and right anchors with an explicit height.

4. **Docs and version.**
   - `README.md` key table, beside `i`: `w`, "why this agent is in its state
     (herdr agent explain); press again to hide. Classic herdr agents only."
   - `bin/herdr-menu-keys`: the same line.
   - `manifest.json`: `1.6.0`.

   → verify: the full suite (Tests below).

5. **Live checks** (disposable microVM, `nixarchy-desktop`, branch plugin):
   - `w` on a classic herdr pane shows a block, or herdr's own error text for a
     non-agent pane, in the dropdown and in the menu.
   - `w` again hides it, and moving the cursor hides it.
   - With demo on, `w` shows the canned blocked example. Take a screenshot of
     it, and check the menu height stays within its budget.
   - The shell log has no herdr warnings.
   - A real blocked agent: only if a coding agent can run in the VM. Otherwise
     it is recorded as **pending**, with the p620 capture in the spec as the
     reference.

   Record the results under Implementation notes. Stop and remove the VM.

   → verify: every item is recorded with its evidence, and pending items are
   labelled.

## Tests

```bash
bash tests/herdr-sessions.sh
shellcheck bin/herdr-sessions bin/herdr-menu-keys tests/herdr-sessions.sh
for f in tests/*.cjs; do node "$f" || exit 1; done
bash tests/qml-load.sh
for t in app-subscription text-scale unload shared-store; do bash tests/$t.sh; done
```

All green, plus the step 5 live record. CI runs the first three.

## Rollback

Revert the PR. The feature is additive: a new subcommand, new model state and a
new key. Nothing existing changes behaviour.

## Review triage
