---
status: draft
issue: 34
spec: spec/2026-12-10-34-herdr-app-guide.md
tiers:
  1: standard  # new parsing of untrusted app output in the shell script, regression-tested with a fake herdr-app
  2: light     # two properties and two text lines in HerdrModel.qml, node tests exist
  3: light     # tests only
  4: light     # README and manifest
reviewers:
  - codex  # plan reviewer and diff reviewer under the team policy (Claude implements, so Codex reviews the diff)
---

# Plan: use the Herdr app the way its own guide says

All steps are sequential and small, so the manager (this session) does them;
no `coders:`.

## Approved decisions (from the spec)

- **D1 sub-agents:** keep `agent.focus --terminal <addr>` for Enter; the app
  documents it as "Show an agent (sub-agents too)". Add a test and a live check.
  Fallback only if the live check fails: `terminal.peek` for a row whose
  terminal has no pane, recorded here as a deviation.
- **D2 config errors:** `app-list` calls `herdr-app status` (bounded 1 s, only
  when `herdr-app ls` succeeded), normalises `.errors` (string as is; object →
  first of `file|path|name|mod` + `: ` + `message|error`, else compact JSON;
  control characters stripped; 120 characters each; at most 3 lines) and outputs
  `appErrors` and `appErrorCount`. Failure of `status` → `appErrors: []`, never
  stale, never fails `app-list`. Tooltip adds `Herdr app: <n> config error(s): <first>`.
  Card and menu show `Herdr app config: <first> (+n more)` in the urgent colour.
  **Not** on the badge, its colour, or the need count (owner's answer).
- **D3 versions:** the plugin's commands are unchanged in 0.1.21; fixtures for
  `ls` with and without `sub_agents`, `status` with and without `errors`.
- README sentence on config errors and `ctrl-alt-shift-escape`.

Plan-level decision: the card line reuses the existing `errorLine()` slot
(`HerdrModel.qml:935`, shown by `Card.qml:266-281`, and the menu draws `Card`,
`Menu.qml:433`). The config error is its **last** fallback, after action, list
and app errors and before "sessions not shown", so one line still shows the
most urgent problem. Smallest change; no new UI element.

## Steps

1. `bin/herdr-sessions:267-280` (`app_window_status`) and `:295-359`
   (`app_merge_jq`), `:362-391` (`cmd_app_list`):
   - In `app_window_status`, after a valid `ls`, run
     `bounded 1 herdr-app status` with the same byte cap and write
     `$RUN_DIR/app-errors.json` as a JSON array of normalised lines (D2). Write
     `[]` first, so every failure path leaves `[]`.
   - Pass it to the merge with `--slurpfile errorsIn` and add
     `appErrors: ($errorsIn[0][0:3])`, `appErrorCount: ($errorsIn[0] | length)`
     to the output object.
   - `tests/herdr-sessions.sh`: the fake `herdr-app` answers `status` from
     `$FAKE_APP_STATUS` (default `{"errors":[]}`), with `FAKE_APP_STATUS_FAIL`
     for timeout and failure. Cases: string errors, object errors (with and
     without known fields), 5 errors (3 shown, count 5), no `errors` key,
     `status` fails, `status` hangs past 1 s, window closed (no `status` call,
     checked in `$FAKE_LOG`), control characters stripped, 200-character entry
     capped; every case still returns the agents.
   → `bash tests/herdr-sessions.sh`, `shellcheck bin/herdr-sessions`.
   Traps: `bounded` and byte caps on every external read; the fake must not
   answer `status` from the `ls` branch (it checks `$1` first); CI has no `rg`.

2. `HerdrModel.qml`: properties `appErrors: []`, `appErrorCount: 0`; set in
   `applyAppList` on success (`:1226-1240`), cleared where `appSessions = []`
   (`:1219`) and when hc is absent; left unchanged on a failed list. `errorLine()`
   (`:935`) gets the config line as the last fallback before hidden sessions;
   `tooltipText()` (`:945`) adds the tooltip part. Badge, `needCount` and colour
   untouched.
   `tests/ui-model.cjs`: errorLine order, `(+n more)` only when count > 1,
   tooltip text, `badgeShown` and the need count unchanged with errors present,
   cleared on hc absent.
   → `node tests/ui-model.cjs`, `bash tests/qml-load.sh`.
   Traps: functions are extracted by regex in the node tests, keep the
   `  function name(` layout; restart the shell (not `reloadPlugins`) to load
   new QML.

3. Tests for D1 and D3: in `tests/herdr-sessions.sh`, an `hc` snapshot with a
   sub-agent (a terminal with `parent` set and a status), `app-list` lists it as
   a row with its own address, and `app-focus <sub-agent>` sends
   `agent.focus --terminal <sub-agent>`. An `ls` fixture with `sub_agents` on a
   terminal and one without parse the same.
   → `bash tests/herdr-sessions.sh`.

4. `README.md` "Desktop app (herdr-core)": config errors line and
   `ctrl-alt-shift-escape`; `manifest.json` version 1.4.0.
   → `node tests/*.cjs` (legacy README/manifest checks).

5. Manager, after review: live checks in a microVM (as in #23), never on the
   owner's own herdr-app files: invalid `keys.json` → line shown, count in
   tooltip, badge unchanged, line gone after the fix, real entry shape added as
   a fixture; a sub-agent started with `hc run` → Enter shows it
   (`herdr-app shot`). Then PR, CI green, merge, nixarchy bump, deploy to p620
   and razer with a bus announcement, nixos_config pin.

## Tests

`for f in tests/*.cjs; do node "$f"; done`, `bash tests/herdr-sessions.sh`,
`shellcheck bin/herdr-sessions bin/herdr-menu-keys`, `bash tests/qml-load.sh`:
all pass.

## Rollback

Revert the merge commit in nixarchy-herdr and re-lock nixos_config at
ef6387f (1.3.0). No data or config is written by these changes.
