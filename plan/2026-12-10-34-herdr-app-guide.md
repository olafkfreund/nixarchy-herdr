---
status: approved
issue: 34
spec: spec/2026-12-10-34-herdr-app-guide.md
tiers:
  1: standard  # new parsing of untrusted app output in the shell script, regression-tested with a fake herdr-app
  2: standard  # model lifecycle, a new refresh trigger and a new card line; tested in the node harnesses
  3: light     # tests only
  4: light     # README and manifest
  5: standard  # live checks in a microVM plus one fixture from the real output
reviewers:
  - codex  # plan reviewer and diff reviewer under the team policy (Claude implements, so Codex reviews the diff)
---

# Plan: use the Herdr app the way its own guide says

All steps are sequential and small, so the manager (this session) does them;
no `coders:`.

## Approved decisions (from the spec)

- **D1 sub-agents:** keep `agent.focus --terminal <addr>` for Enter; the app
  documents it as "Show an agent (sub-agents too)". Add tests and a live check.
  Fallback only if the live check fails: `terminal.peek` for a row whose
  terminal has no pane, recorded here as a deviation.
- **D2 config errors:** `app-list` calls `herdr-app status` (bounded 1 s, only
  when the window is open), normalises `.errors` (string as is; object → first
  of `file|path|name|mod` + `: ` + `message|error`, else compact JSON; control
  characters stripped; 120 characters each; at most 3 lines) and outputs
  `appErrors` and `appErrorCount`. Any failure of `status` → `appErrors: []`,
  `appErrorCount: 0`; never stale, never fails `app-list`. Tooltip mentions the
  count and the first line. Card and menu show `Herdr app config: <first> (+n more)`
  in the urgent colour, hidden when there are none, accessible name equal to the
  text. **Not** on the badge, its colour, or the need count (owner's answer).
- **D3 versions:** the plugin's commands are unchanged in 0.1.21; fixtures for
  `ls` with and without `sub_agents`, `status` with and without `errors`.
- README sentence on config errors and `ctrl-alt-shift-escape`.

## Plan-level decisions (after the Codex plan review, r1)

- **P1 own line, not the shared error slot.** `errorLine()` returns the first
  of several errors (`HerdrModel.qml:935-941`), so a config error there would be
  hidden by any other one. The card gets its own line under the existing error
  line (`Card.qml:266-281`); the menu draws `Card` (`Menu.qml:433`), so both
  get it.
- **P2 a refresh trigger.** app-list runs only on hc events, actions and
  retries (`HerdrModel.qml:313,1159-1171,1429,1440`); an app config edit is not
  an hc event. `refresh()` (`HerdrModel.qml:216`, every 3 s while a card or the
  menu is open, `:1275`) also calls `appRunList()` while `opened`. The badge
  and tooltip refresh only on hc events, so the tooltip can lag until the next
  agent change or the next open; accepted (the tooltip is not the main place).
- **P3 only the list asks.** `status` runs in `cmd_app_list` when the target is
  empty and the window is open, never in `app_window_status`, which
  `app_start_window` (focus, new space) and the kill recheck
  (`bin/herdr-sessions:1310,1385,1410`) also use.
- **P4 failure isolation.** `$RUN_DIR/app-errors.json` is written as `[]`
  before anything else; the normalised result goes to a temp file and replaces
  it only after `jq -e 'type == "array"'` passes. The merge reads
  `($errorsIn[0] // []) | if type == "array" then . else [] end`.
- **P5 tooltip** adds one comma-joined part (`Herdr app: <n> config error(s): <first>`),
  like the other parts, not a separate line.

## Steps

1. `bin/herdr-sessions` `cmd_app_list` (`:362-391`) and `app_merge_jq`
   (`:295-359`): P3 and P4 as above; output `appErrors` (at most 3) and
   `appErrorCount`. The demo `app-list` payload (`:1439-1440`) gets
   `"appErrors":[],"appErrorCount":0`.
   `tests/herdr-sessions.sh`: the fake `herdr-app` dispatches `status` **before**
   the open-window `ls` shortcut (`:161-189`), logs `app-call-status` to
   `$FAKE_LOG`, answers from `$FAKE_APP_STATUS` (default `{"errors":[]}`) with
   `FAKE_APP_STATUS_FAIL=fail|hang|garbage|huge`. Cases, each against a known
   agent snapshot, asserting `.ok`, identical `sessions` and `windowOpen`:
   string errors; object errors with and without known fields; 5 errors (3
   shown, count 5); no `errors` key; `errors` not an array; malformed JSON;
   oversized output; fail; hang past 1 s; control characters stripped; a
   200-character entry capped; window open → `status` logged; window closed →
   not logged; `app-focus`, `app-new` and the kill recheck → not logged.
   → `bash tests/herdr-sessions.sh`, `shellcheck bin/herdr-sessions`.
   Traps: `bounded` and byte caps on every external read; `bounded 1` can take
   up to 2 s (`timeout -k 1`), not a strict 1 s; CI has no `rg`.

2. `HerdrModel.qml`: properties `appErrors: []`, `appErrorCount: 0`, set in
   `applyAppList` on success (`:1226-1240`), cleared with `appSessions = []`
   (`:1220`, hc absent), kept on a failed list and on a stale generation.
   `refresh()` calls `appRunList()` while `opened` (P2). New
   `appConfigLine()` returns `Herdr app config: <first> (+n more)` or `""`;
   `tooltipText()` (`:945`) adds the P5 part. Badge, colour and `needCount`
   untouched.
   `Card.qml`: a `Text` under the error line (`:266-281`), visible when
   `panel.appConfigLine() !== ""`, plain text, elided, urgent colour,
   `Accessible.name` equal to its text; `Panel.qml`/`Menu.qml` pass nothing
   new (the card reads the model through `panel`).
   Tests: `tests/session-actions.cjs` lifecycle (set on success, cleared by
   the next successful empty or closed-window payload, kept on a list failure,
   ignored on a stale generation, cleared when hc is absent; `refresh()` while
   opened starts an app-list, closed does not); `tests/ui-model.cjs`
   (`appConfigLine` texts, tooltip part, badge visibility, colour and count
   unchanged with errors); `tests/ui-card.cjs` (the line's binding, colour and
   accessible name; shown together with another error).
   → the full node suite, `bash tests/qml-load.sh`.
   Traps: node tests extract functions by regex, keep `  function name(`
   layout; restart the shell (not `reloadPlugins`) to load new QML.

3. D1 and D3 tests: `tests/session-actions.cjs`, a parent agent and its
   sub-agent in one app row, cursor on the sub-agent, `activateCursor()` → the
   command carries the sub-agent's address, not the parent's.
   `tests/herdr-sessions.sh`: `app-list` lists the sub-agent as a row with its
   own address; `app-focus <sub-agent>` sends `agent.focus --terminal <sub-agent>`;
   `ls` fixtures with and without `sub_agents` give the same rows.
   → full suite.

4. `README.md` "Desktop app (herdr-core)": config errors line and
   `ctrl-alt-shift-escape`; `manifest.json` version 1.4.0.
   → full suite (legacy README/manifest checks).

5. Live checks in a microVM (as in #23), never on the owner's own herdr-app
   files: invalid `keys.json` → card and menu line shown, tooltip part, badge
   unchanged; fixed → line gone within one refresh while the menu stays open
   (P2), without any agent action; a sub-agent started with `hc run` → Enter on
   its row shows it (`herdr-app shot`). Add the real `status` error shape as a
   fixture in `tests/herdr-sessions.sh` and rerun the suite **before** the diff
   review. Then the Codex diff review, PR, CI green, merge, nixarchy bump,
   deploy to p620 and razer with a bus announcement, nixos_config pin.

## Implementation notes and deviations (step 5, microVM)

Checked on 2026-12-10 in a disposable `nixarchy-desktop` microVM
(`herdr34-1796893061`), with the branch's plugin copied into the guest, and the
host's herdr-app 0.1.18 and herdr-core 0.1.21 run from the shared store. The
owner's own files were not touched.

- **D2 passed.** An invalid `keys.json` gave `herdr-app status` `.errors` =
  `["keys.json was not applied: key must be a string at line 1 column 3\n"]`
  (strings, with a trailing newline). The open menu showed
  `Herdr app config: keys.json was not applied: …` on its own urgent line under
  the header. After restoring the file, the line was gone within one poll while
  the menu stayed open, with no agent activity (P2). That shape is now fixture
  96, and lines are trimmed (the newline had become a trailing space).
- **D1: the fallback applies (deviation, as the spec allowed).** For a
  sub-agent without a pane (`hc run` from an agent), `agent.focus --terminal`
  answers `ok` and shows nothing: the app kept the parent. `terminal.peek` shows
  it the way the app's own sidebar does ("helper · needs you · from t15", keep
  and close). `app-focus` now peeks when `herdr-app ls` lists the address only
  in a parent's `sub_agents` and nowhere with a pane; everything else keeps
  `agent.focus` (tests 101). Through the plugin, the helper opened in the peek;
  an agent with a pane still took `agent.focus`.
- **D3:** the real 0.1.18 `ls` gives `sub_agents` as a list of addresses
  (`["t14"]`), not objects; fixture 100 corrected.
- **Bug found and fixed (deviation, outside the planned steps).** The app runs
  under a Nix wrapper, so its process name is `.herdr-app-wrap`, and
  `pgrep -x herdr-app` finds nothing. That is true on p620 too (checked with
  `pgrep` while the app ran). `app-focus` focused the agent and then failed with
  "could not find herdr-app window", and could start a second `herdr-app`.
  `app_window_match` now matches both names; the fake `pgrep` honours a process
  name (tests 75, wrapped and another program).
- **Not checked live:** the bar tooltip and badge (no hover in the VM); covered
  by `tests/ui-model.cjs`. Remote sub-agents (no second machine in the VM).
- In the VM, `grim` hung once after a focus change; `herdr-app shot` was used
  for the app window.

## Tests

```bash
for f in tests/*.cjs; do node "$f" || exit 1; done
bash tests/herdr-sessions.sh
shellcheck bin/herdr-sessions bin/herdr-menu-keys
bash tests/qml-load.sh
```

All pass.

## Rollback

Revert the merge commit in nixarchy-herdr and re-lock nixos_config at
ef6387f (1.3.0). Nothing is written to the owner's files by these changes.

## Review triage

- codex r1: 7 findings (model not reported; run through the agent-mcp CLI,
  because this session's MCP server is stale: `bwrap: Can't mount on symlink destination /home/olafkfreund/.npmrc`)
- codex r1 F1 [blocker] config edits never reach the UI (no hc event) => accepted: P2, step 5 checks it live
- codex r1 F2 [blocker] errors file not failure-isolated, merge can fail and go stale => accepted: P4, step 1 cases
- codex r1 F3 [blocker] shared error slot hides the config line; no a11y check => accepted: P1, step 2 card tests
- codex r1 F4 status probe on focus/new/kill paths => accepted: P3, step 1 negative log cases
- codex r1 F5 step 3 skips Enter dispatch => accepted: step 3 `activateCursor()` test
- codex r1 F6 missed session-actions.cjs harness, badge colour, demo payload => accepted: steps 1 and 2
- codex r1 F7 `node tests/*.cjs` wrong; step 5 untiered => accepted: loop in Tests, tier 5
- codex r1 claim: fake dispatches `status` as `ls` => confirmed (`tests/herdr-sessions.sh:183`), fixed in step 1
- codex r1 claim: `appSessions = []` at 1220 not 1219 => confirmed, corrected
- codex diff r1: 4 findings (model not reported; agent-mcp CLI run)
- codex diff r1 F1 [blocker] app-focus compared ls addresses without the space's machine => fixed: addresses qualified with `<machine>/`, tests 101 (local t9 vs razer/t9)
- codex diff r1 F2 [blocker] normaliser regex on a huge entry could stall the list => fixed: only the first three entries are normalised, each cut to 400 characters before the regexes, `jq` bounded at 2 s; test 96 (30 KB entry, under 3 s)
- codex diff r1 F3 byte cap passed a reply stripped of its newline; two JSON documents accepted => fixed: reply measured in a file, read with `--slurp` and exactly one document; tests 95 (valid JSON over the cap) and 96 (two documents)
- codex diff r1 F4 unknown-object fallback never shown in the test => fixed: test 90 shows it
- codex diff r1 claim: suites pass => unverified by Codex (read-only sandbox); run here: node suite, `tests/herdr-sessions.sh` (216 ok), shellcheck, `tests/qml-load.sh` all pass
