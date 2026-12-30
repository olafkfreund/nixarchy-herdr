---
status: draft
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

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a remote host cannot make a key act on a local agent | script case 108 and `tests/session-actions.cjs` | pre-merge |
| O2 a pane id starting with `-` is refused | script case 109 and `tests/session-actions.cjs` | pre-merge |
| O3 a good poll is never "could not start" | `tests/session-actions.cjs`, all orders of the three signals | pre-merge |
| O4 no dialog on a closed surface, and the next opening says why | `tests/session-actions.cjs` | pre-merge |
| O5 a prompt ends within seconds of its limit | script case 110: local, remote and cancelled | pre-merge |
| O6 the kill dialog names every sub-agent, and a loop ends | script case 111 | pre-merge |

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
   - Node: with that row in the menu and the same machine connected in hc, `i`,
     `K`, `x` and Enter start no `app-*` command. A real app row from
     `app-list --remote` still does.

   → verify by `bash tests/herdr-sessions.sh` and `node tests/session-actions.cjs`
   Deps: none
   Traps: an agent's own `kind` (the "permission" note) is a different field and
   stays; assign new objects, not changed ones, or QML sees no change
   Skills: none
2. `HerdrStore.qml:296`, `HerdrModel.qml:222-260, 1136`: signals and closed
   surfaces (O3, O4).
   - `startFailed`: return when `proc.gotExit` is set.
   - `onResult`: for a changed kill while `opened` is false, set `pendingNotice`,
     call `HerdrStore.settle()` and return, without touching the confirm state.
   - `onOpenedChanged`: opening sets `actionError` to `pendingNotice` and clears
     it, before `claimActions()`.
   - One property holds the notice text, for this and for `claimActions`.
   - Node, O3: for `list`, `applist` and `host` runs, every order of output, exit
     and `running` false that includes an exit gives exactly one good result. A
     run with neither output nor exit fails exactly once.
   - Node, O4: a changed reply after a close opens no dialog and focuses no card.
     Opening shows the notice, and opening again does not. While open, and while
     pinned, the dialog opens as now.

   → verify by `node tests/session-actions.cjs`, `bash tests/unload.sh` and
   `bash tests/shared-store.sh`
   Deps: 1
   Traps: `tests/unload.qml:135` checks the same text for an unloaded menu; the
   opening handler is not a named function, so the node test takes its body from
   the source, as `anyOpen` is taken there
   Skills: none
3. `bin/herdr-sessions:1203-1210`: prompt limits (O5).
   - Add `-k 5` to the three `timeout` calls, and make the ssh one 310.
   - Case 110 puts a small `timeout` first on PATH that turns 300 into 2 and 310
     into 12 and then runs the real one with every other argument unchanged. The
     script gets no test switch. The fake herdr ignores TERM.
   - Three runs at the same time: local, through the fake ssh, and a local prompt
     that gets TERM after it has started. In each, the logged herdr process is
     gone within 10 seconds, and the first two answer `status: "timeout"`.

   → verify by `bash tests/herdr-sessions.sh`
   Deps: 1
   Traps: exit 137 is a timeout as well as 124 (`timed_out`); the remote command
   is one line because `printf %q` breaks on newlines; the cancelled script exits
   at once and leaves the KILL to `timeout`
   Skills: none
4. `bin/herdr-sessions:346-376, 1572-1590`: the complete list for a kill (O6).
   - Add `descendants($children)` to the jq program: breadth first, with a visited
     set that starts with the agent itself.
   - With a target address, only that agent gets the complete list and the others
     get none. Without one, nothing changes.
   - Both lists are sorted by the same `unique_by(.address)`, so a tree within 16
     levels gives the same key as before and is not asked about twice.
   - `cmd_app_kill` refuses a list whose key is over 65536 bytes.
   - Case 111:
     - a chain with 20 descendants: `app-list` gives 16; `app-kill` with those 16
       is refused, names all 20 and calls no `hc kill`; the returned key ends it
     - a loop of three agents finishes in under 2 seconds and names the other two
     - 500 agents: `app-kill` answers in under 5 seconds
     - 1600 long addresses are refused and nothing is ended
   - Existing cases 59, 60, 73, 83 and 87 stay as they are.

   → verify by `bash tests/herdr-sessions.sh`
   Deps: 1
   Traps: jq runs under `bounded 5`; `die` inside `$(…)` ends only the subshell,
   so `cmd_app_kill` checks `.ok`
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

None yet.

## Evidence

None yet.

## Review triage

None yet.
