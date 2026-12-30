---
status: approved
issue: 41
spec: spec/2026-12-30-41-safety-races.md
# coders: none. The steps are short and share files, so the manager does them in one session.
reviewers:
  - codex          # plan review: agent-team is on and most steps are heavy
  - codex (diff)   # diff review by a provider that did not write the code
  - agy (diff)     # second diff review: the owner asked for agy, and this task is security and concurrency
tiers:
  1: "heavy — security: what a remote host may make this machine do"
  2: "heavy — concurrency: order of process signals, and a reply after a close"
  3: "heavy — concurrency: ending processes here and on a remote host"
  4: "heavy — decides which agents a kill may end"
  5: "light — README and version, checked by the existing suites"
files:
  - bin/herdr-sessions
  - HerdrStore.qml
  - HerdrModel.qml
  - HerdrActions.qml
  - tests/*
  - README.md
  - manifest.json
  - plan/2026-12-30-41-safety-races.md
dependencies: []
---

# Plan: safety and race fixes from the December review

## Approved decisions (from the spec)

- **Remote rows:** `kind` is dropped from every row of a host's own list, in the
  script and again in the store. The store also sets `host` to the host it
  polled. Desktop-app rows come only from this machine's `app-list`.
- **Pane ids:** the part before the colon starts with a letter, digit or
  underscore.
- **Poll signals:** `HerdrStore.startFailed` does nothing once the exit is in.
- **Kill reply after a close:** no dialog. The surface shows "the agents to end
  changed; press the key again" the next time it opens. A pinned panel counts as
  open.
- **Prompt limits:** `timeout -k 5 300` for herdr, here and on the remote host,
  and `timeout -k 5 310` around ssh.
- **Sub-agents:** the normal list keeps its 16-level limit. `app-kill` works out
  the complete list for the one agent, and asks again if the dialog did not show
  all of it. More than 64 KB of addresses is refused with "too many agents to
  end at once".
- **Rejected:** a new field for app rows, refusing a host's whole answer, no
  limit for the normal list, asking `hc` before every dialog, and `--` before
  pane ids.

## Where this plan differs from the spec

Found in the plan review. Approving this plan approves these three points.

- **O3 is protection, not a bug users see.** With Quickshell 0.3.2, 280 runs of
  seven kinds of command always gave output, then exit, then "stopped". A
  command that could not start gave only "stopped". The guard is one line and
  matches `HerdrActions`, so it stays. If "stopped" ever came first, it would
  look the same as a failed start, and this plan does not cover that.
- **O4 for the menu:** the notice is kept in `HerdrActions`, not in the model,
  because the menu may be unloaded between the reply and the next opening.
- **O6 has a limit.** The complete list is read just before the agent is ended,
  but `hc kill` cannot check it. A sub-agent that starts in that instant ends
  without having been named. The spec's sentence "nothing can be ended before
  the complete list was shown" means the list as read at that moment. Closing
  the gap needs a change in herdr-core.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a remote host cannot make a key act on a local agent | script case 108 and `tests/session-actions.cjs` | pre-merge |
| O2 a pane id starting with `-` is refused | script case 109 and `tests/session-actions.cjs` | pre-merge |
| O3 a good poll is never "could not start" | `tests/session-actions.cjs`, every order Quickshell gives, and exit first | pre-merge |
| O4 no dialog on a closed surface, and the next opening says why | `tests/session-actions.cjs` and `tests/unload.sh` | pre-merge |
| O5 a prompt ends within seconds of its limit | script case 110: local, remote and cancelled | pre-merge |
| O6 the kill dialog names every sub-agent known when it is confirmed, and a loop ends | script case 111 | pre-merge |

## Steps

1. `bin/herdr-sessions:134, 862`, `HerdrStore.qml:358`, `HerdrModel.qml:202`:
   the trust boundary (O1, O2).
   - `cmd_list_remote`: `map(del(.kind) | .host = $host | …)`.
   - `applyHostPayload`: store a copy of each row without `kind` and with `host`
     set to the polled host.
   - Both pane checks: `[A-Za-z0-9_][A-Za-z0-9_-]{0,31}` before the colon.
   - Correct the comment in `cmd_focus`, which becomes true.
   - Case 108: the fake ssh answers with a row `kind: "app"`, `spaceId` and an
     agent with pane `t1`. The output has no `kind` and names the right host.
   - Case 109: `-h:1`, `--help:1` and `-x:p1` for focus, explain and prompt,
     local and remote: "not a pane id" and an empty call log. `w1:p2` and `_a:1`
     still reach herdr.
   - Node, store: give `applyHostPayload` the uncleaned row, with a `host` that
     is wrong. The stored row has no `kind` and the polled host.
   - Node, model: with that stored row and the same machine connected in hc:
     - `i` starts nothing
     - `K` and `x` open the session dialog, and confirming runs
       `--host <host> kill`, never `app-kill`
     - Enter runs `focus` or `open` with `--host`, never `app-focus`
     - `a` and `n` in `tests/legacy-menu.cjs` take the session path
     - a real app row from `app-list --remote` still takes the app path
   - Node, `validPane` itself: refuses `-h:1`, `--help:1` and `-x:p1`, accepts
     `w1:p2` and `_a:1`. Enter on a row with a refused id still opens its session,
     as now.

   → verify by `bash tests/herdr-sessions.sh`, `node tests/session-actions.cjs`
   and `node tests/legacy-menu.cjs`
   Deps: none
   Traps: an agent's own `kind` (the "permission" note) is a different field and
   stays; assign new objects, not changed ones, or QML sees no change
   Skills: none
2. `HerdrStore.qml:296`, `HerdrModel.qml:222-260, 1136`, `HerdrActions.qml:114-144`:
   signals and closed surfaces (O3, O4).
   - `startFailed`: return when `proc.gotExit` is set.
   - `onResult`: for a changed kill while `opened` is false, leave the confirm
     state alone, call `HerdrStore.settle()` and keep the notice:
     - the menu hands the reply back to `HerdrActions.unclaimed`, where a reply
       for an unloaded menu already goes, and `claimActions()` shows it
     - a bar panel, which is never unloaded, keeps it in `pendingNotice` and shows
       it when it opens
   - Both are used up by one opening. A notice and another waiting error are
     joined with "; ", as `claimActions` does.
   - One property holds the notice text.
   - Node, O3: for `list`, `applist` and `host` runs, the orders output, exit,
     stopped; exit, output, stopped; and exit, stopped, output each give one good
     result. "Stopped" alone fails exactly once.
   - Node, O4: a changed reply after a close opens no dialog and focuses no card.
     Opening shows the notice, and opening again does not. The same with another
     error waiting. While open, and while pinned, the dialog opens as now.
   - `tests/unload.qml`, a new case next to case 5: close, reply, unload, open a
     new menu. It shows the notice once. Case 5 keeps the other order.

   → verify by `node tests/session-actions.cjs`, `bash tests/unload.sh` and
   `bash tests/shared-store.sh`
   Deps: 1
   Traps: changing `unclaimed` makes every open menu claim at once
   (`HerdrModel.qml:1186`), so a closed menu must not claim its own notice;
   assigning an empty `unclaimed` would fire the signal again
   Skills: none
3. `bin/herdr-sessions:1203-1210`: prompt limits (O5).
   - Add `-k 5` to the three `timeout` calls, and make the ssh one 310.
   - Case 110 puts a small `timeout` first on PATH that shortens the limits by an
     environment variable and passes every other argument on unchanged. The script
     itself gets no test switch. The fake herdr ignores TERM and logs its pid when
     it starts. The cases run at the same time:
     - limit reached, local, and through the fake ssh: with a limit of 2 seconds,
       herdr is gone within 10 and the answer has `status: "timeout"`
     - cancelled, local: with a limit of 60 seconds, TERM is sent once the fake has
       started, and herdr is gone within 8 seconds of it
     - connection lost: the same limit, with the broken-pipe fake of case 10, and
       herdr is gone within 9 seconds
   - Each run has its own outer watchdog of 20 seconds and a cleanup that kills the
     logged pid, so a failing run cannot hang the suite.

   → verify by `bash tests/herdr-sessions.sh`
   Deps: 1
   Traps: exit 137 is a timeout as well as 124 (`timed_out`); the remote command
   is one line because `printf %q` breaks on newlines; the cancelled script exits
   at once and leaves the KILL to `timeout`
   Skills: none
4. `bin/herdr-sessions:346-376, 1483, 1572-1590`: the complete list for a kill
   (O6).
   - Add `descendants($children)` to the jq program: breadth first, with a visited
     set that starts with the agent itself.
   - With a target address, select that agent first and give it the complete list.
     Without one, nothing changes.
   - Both lists are sorted by the same `unique_by(.address)`, so a tree within 16
     levels gives the same key as before and is not asked about twice.
   - `cmd_app_kill` answers "too many agents to end at once" when the key it was
     given or the one it worked out is over 65536 bytes.
   - The fake `hc` can read its snapshot from a file, because one environment
     string is limited to 128 KB.
   - Case 111, each with an exact answer and a check of the kill log:
     - a chain with 20 descendants: `app-list` gives 16; `app-kill` with those 16
       is refused, names all 20 and ends nothing; the returned key ends it
     - a loop of three agents finishes in under 2 seconds and names the other two
     - a chain of 500: `app-kill` names all 499 in under 5 seconds
     - 2500 children with long addresses, from the snapshot file: refused with the
       message above; the same for a given key of 66 KB
   - Existing cases 59, 60, 73, 83 and 87 stay as they are.

   → verify by `bash tests/herdr-sessions.sh`
   Deps: 1
   Traps: jq runs under `bounded 5`; `die` inside `$(…)` ends only the subshell,
   so `cmd_app_kill` checks `.ok`; a key of 66 KB still fits in one argument
   Skills: none
5. `README.md`, `manifest.json`: say that ending an agent asks again when it has
   more sub-agents than the dialog showed. Version 1.6.2.

   → verify by all suites under Tests
   Deps: 4
   Traps: none
   Skills: none

## Post-merge

1. Update the plugin's pin in the flake when the owner wants it on the desktop.

## Tests

Write each new case first and record it failing. Never touch a real session,
agent or host.

- `bash tests/herdr-sessions.sh`: every line `ok`
- `for f in tests/*.cjs; do node "$f" || exit 1; done`: exit 0
- `tests/qml-load.sh`, `shared-store.sh`, `unload.sh`, `explain.sh`,
  `text-scale.sh` and `app-subscription.sh`: exit 0
- `shellcheck bin/herdr-sessions bin/herdr-menu-keys tests/herdr-sessions.sh`:
  clean

## Rollback

Revert the merge commit. No stored data or file format changes.

## Deviations

- Step 1: the store sets `kind` to an empty string instead of deleting it. A row
  with a `__proto__` key would otherwise still get one.
- Step 2: any failure that arrives on a closed surface waits for its next opening,
  not only the "changed" reply. Before, opening cleared it unseen.
- Step 4: `HerdrModel.appKill` refuses a key over 64 KB as well, because Linux
  would not start the script with one over 128 KB.
- Step 4, a limit found while coding: the shell's `ConfirmDialog` grows with its
  text and does not scroll. The question names every sub-agent, but a very long
  list can run off a small card. A wide tree could already do this before. Left
  to #43, which changes this dialog.

## Evidence

- 1 red: `node tests/session-actions.cjs` → "the store drops kind"
- 1 red: `bash tests/herdr-sessions.sh`, cases 108-109 with the old script → 37 of 40 FAIL
- 1: `bash tests/herdr-sessions.sh`, cases 108-109 → 40 ok
- 1: `node tests/session-actions.cjs` and `node tests/legacy-menu.cjs` → exit 0
- 2 red: `node tests/session-actions.cjs` → "list is a good result, order exit,stopped,out"; "menu: no dialog while closed"
- 2 red: `bash tests/unload.sh` → "FAIL case 8: a closed menu must not open the dialog"
- 2: `node tests/session-actions.cjs`, `bash tests/unload.sh` and `bash tests/shared-store.sh` → exit 0
- 3 red: `bash tests/herdr-sessions.sh`, case 110 with the old script → 4 of 6 FAIL, herdr still running past each deadline
- 3: `bash tests/herdr-sessions.sh`, case 110 → 6 ok
- 4 red: `bash tests/herdr-sessions.sh`, case 111 with the script of step 3 → 6 of 13 FAIL, "nothing was ended before that" among them
- 4: `bash tests/herdr-sessions.sh`, case 111 → 13 ok
- 5: `bash tests/herdr-sessions.sh`, in seven parts at once → 375 ok, 0 FAIL
- 5: `for f in tests/*.cjs; do node "$f" || exit 1; done` → exit 0
- 5: `tests/qml-load.sh`, `shared-store.sh`, `unload.sh`, `explain.sh`, `text-scale.sh`, `app-subscription.sh` → exit 0 each
- 5: `shellcheck bin/herdr-sessions bin/herdr-menu-keys tests/herdr-sessions.sh` → clean
- O1: `bash tests/herdr-sessions.sh`, case 108, and `node tests/session-actions.cjs` → pass
- O2: `bash tests/herdr-sessions.sh`, case 109, and `node tests/session-actions.cjs` → pass
- O3: `node tests/session-actions.cjs` → pass
- O4: `node tests/session-actions.cjs` and `bash tests/unload.sh`, case 8 → pass
- O5: `bash tests/herdr-sessions.sh`, case 110 → pass
- O6: `bash tests/herdr-sessions.sh`, case 111 → pass
- 1 red: `node tests/session-actions.cjs` → "the store drops an inherited kind"
- 1: `node tests/session-actions.cjs` → exit 0 at fe9456a
- 5: all suites again at fe9456a → 375 script cases ok, 8 node suites and 6 QML harnesses exit 0, shellcheck clean

## Review triage

Codex (`gpt-6.2-astra`, medium) reviewed the first draft on 2026-12-30: NOT
READY. The manager measured the signal order for F1, read `hc kill --help` for
F3, and confirmed the rest by reading the code.

- codex r1: 6 findings
- codex r1 F1 [blocker] the plan promised every signal order, but "stopped" first looks like a failed start => fixed (plan/2026-12-30-41-safety-races.md)
- codex r1 F2 [blocker] the notice is lost when the menu is unloaded after the reply => fixed (plan/2026-12-30-41-safety-races.md)
- codex r1 F3 [blocker] the kill cannot check the list, so a sub-agent started at that instant is not named => fixed (plan/2026-12-30-41-safety-races.md)
- codex r1 F4 the cancel test could pass with cancelling broken => fixed (plan/2026-12-30-41-safety-races.md)
- codex r1 F5 the large test snapshot would not fit in an environment string, and a large given key had the wrong message => fixed (plan/2026-12-30-41-safety-races.md)
- codex r1 F6 the store's own check and `validPane` were not tested directly => fixed (plan/2026-12-30-41-safety-races.md)

Both reviewed the diff at 545167d on 2026-12-30. Codex (model not reported): NOT
READY. agy (model not reported): READY; it could run no commands and read the
files only. The manager confirmed codex-diff F1 in Quickshell itself and the
rest by reading the code. Nobody has reviewed the fixes.

- codex-diff r1: 4 findings
- codex-diff r1 F1 a remote row with a `__proto__` key still counts as a desktop-app row => fixed (fe9456a)
- codex-diff r1 F2 an action error that arrives while closed is lost beside the notice => fixed (fe9456a)
- codex-diff r1 F3 a key over 128 KB stops the script from starting, so its message never shows => fixed (fe9456a)
- codex-diff r1 F4 the prompt test runs have no watchdog of their own => fixed (fe9456a)
- agy-diff r1: 1 finding
- agy-diff r1 F1 the prompt test runs have no watchdog of their own => fixed (fe9456a)
