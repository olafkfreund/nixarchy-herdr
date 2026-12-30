---
status: draft
issue: 42
# coders: none. The steps build on each other in the same files, so the manager does them in one session.
reviewers:
  - codex          # plan review: agent-team is on and the steps are not all light
  - codex (diff)   # diff review by a provider that did not write the code
tiers:
  1: "standard — changes how a failed list is reported, with regression cases"
  2: "standard — sorts ssh failures into fixed reasons, with a fake ssh"
  3: "standard — new store state and hosts-file parsing, with node and headless QML cases"
  4: "light — small fixes in existing lines, checked by the suites"
  5: "light — README, version and CI syntax check"
files:
  - bin/herdr-sessions
  - HerdrStore.qml
  - HerdrModel.qml
  - Menu.qml
  - tests/*
  - .github/workflows/ci.yml
  - README.md
  - manifest.json
  - plan/2026-12-30-42-honest-errors.md
dependencies: []
---

# Plan: honest errors, say what failed instead of showing nothing

## Why

The plugin often shows "empty" when it means "broken":

- `herdr session list` fails but prints JSON: the card says there are no
  sessions (`bin/herdr-sessions:621` drops the exit code).
- This machine has no herdr: every ssh host shows as empty, because the local
  check runs before the remote branch (`:1592`).
- jq is missing: the error itself is built with jq, so the output is broken
  JSON (`:54`, `:242`).
- A host fails: the menu shows only `–`. ssh's reason goes to `/dev/null`
  (`:823`), and the script's own error is dropped (`HerdrStore.qml:340`).
- `herdr.json` has a mistake: it is ignored without a word, and
  `"hosts": "lab"` is read as the hosts `l`, `a` and `b` (`HerdrStore.qml:595`).
- `herdr.json` is created after the shell starts: a missing file cannot be
  watched, so it may not be picked up until a restart.

## Proposed outcome

- **O1.** A failed or malformed `herdr session list` shows an error, never "no
  sessions".
- **O2.** Remote hosts are listed on a machine without herdr.
- **O3.** Without jq, the script prints valid JSON that says so.
- **O4.** The menu says why a host failed: login refused, host key problem, name
  not found, timed out, unreachable, or an unexpected answer. It also says when
  herdr is not installed there.
- **O5.** A mistake in `herdr.json` is named in the menu, and valid hosts in the
  same file still work.
- **O6.** A `herdr.json` created while the shell runs is used the next time the
  menu polls.
- **O7.** The small fixes in step 4 hold.

## Design

- **Fixed reasons, never raw ssh text.** ssh's stderr goes to a private file in
  `RUN_DIR`. Only its first 4096 bytes are read, only when ssh exits 255, and
  only to pick one of our own messages. A banner or hostile text cannot reach
  the screen.
- **"No herdr" is an answer, not a failure.** `list` without herdr returns
  `"ok":true,"missing":true`. Machines with only `hc` keep working.
- **Store state:** `hostError` (host to reason) and `hostsFileError`, next to
  the existing `hostState`. `hostState` keeps its values, so the title marks and
  `hostUnchecked` do not change.
- **Where it shows:** the existing `errorLine()` in the menu only, after the
  current messages: the hosts-file mistake first, then failed hosts. The bar
  badge, bar panel and tooltip do not change. Issue #43 gives each host its own
  status line.
- **Rejected:**
  - showing ssh's own words: untrusted and often long
  - a retry timer for the hosts file: the poll already runs while the menu is
    open
  - rejecting the whole file for one bad name: the good hosts should still work
- **Risks:**
  - A host that is often off now shows a line in the menu each time. It has the
    lowest priority, and #43 makes it calmer.
  - #41 touches the same script and store. Whichever merges second is rebased
    and retested.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a failed list shows an error | new cases in `tests/herdr-sessions.sh` | pre-merge |
| O2 remote hosts work without local herdr | new case with only `hc`, `jq` and a fake ssh on PATH | pre-merge |
| O3 valid JSON without jq | new case with no jq on PATH, output parsed by the real jq | pre-merge |
| O4 the menu says why a host failed | one script case per reason, and `errorLine` cases in `tests/ui-model.cjs` | pre-merge |
| O5 hosts-file mistakes are named | `parseHosts` cases in `tests/ui-model.cjs` | pre-merge |
| O6 a late hosts file is used | new case in `tests/shared-store.qml` | pre-merge |
| O7 small fixes hold | cases named in step 4 | pre-merge |

## Steps

1. `bin/herdr-sessions:241-250, 616-623, 1589-1595`: honest local list.
   - Print the "jq is not installed" error as a fixed string.
   - Keep the exit code of `herdr session list` through the `head` pipe with
     `PIPESTATUS`, as the snapshot call at `:605` does. Check the size cap
     before the exit code, because a cut-off pipe also ends non-zero.
   - Errors: "herdr did not answer in time" (124 or 137), "herdr session list
     failed (exit N)", "could not reach herdr" (empty), and "unexpected output
     from herdr" when `.sessions` is not an array.
   - In the dispatcher, test `$HOST` before looking for local herdr. Add
     `"missing":true` to the answer given when herdr is not installed.

   → verify by `bash tests/herdr-sessions.sh`
   Deps: none
   Traps: the file runs under `set -e`; `die` exits 0 by design; demo mode must
   still run without herdr
   Skills: none
2. `bin/herdr-sessions:168-179, 815-840`: say why a host failed.
   - Send ssh's stderr to `$RUN_DIR/remote.err`.
   - Add `ssh_reason <rc> <file>`, used by `cmd_list_remote`:
     - 124 or 137: "<host> timed out"
     - 255 with "Host key verification failed": "<host>: host key not accepted"
     - 255 with "Permission denied": "<host>: ssh login refused"
     - 255 with "Could not resolve hostname": "<host>: name not found"
     - 255 with "timed out": "<host> timed out"
     - anything else: "<host> is unreachable"
   - Exit 0 with no output: "unexpected output from <host>".
   - Pass `missing` through from the remote answer.
   - Add `ServerAliveInterval=15` and `ServerAliveCountMax=3` to `SSH_OPTS`.

   → verify by `bash tests/herdr-sessions.sh`, with the fake ssh extended by
   `FAKE_SSH_ERR`
   Deps: 1
   Traps: write stderr to a file, never a pipe, because the ssh master stays
   alive for 60 s and would hold a pipe open; some existing cases expect "is
   unreachable" for an empty answer and must be updated on purpose
   Skills: none
3. `HerdrStore.qml:173, 321-347, 566-611`, `HerdrModel.qml:140, 849-855`:
   carry the reasons to the menu.
   - `applyHostPayload` keeps `data.error`, or "herdr is not installed" when
     `missing` is set, in `hostError[host]`. A good answer clears it.
     `applyHosts` drops it for removed hosts.
   - `complete()` passes the output on, not `""`, when the script exits
     non-zero, and treats it as failed.
   - `parseHosts` returns `{ hosts, error }`. `hosts` must be an array of
     strings. Errors: "herdr.json is not valid JSON", "herdr.json: hosts must be
     a list", "herdr.json: N host names not accepted". An empty or missing file
     is not an error.
   - On `onLoadFailed`, set `hostsMissing`. While it is set, `refresh()` reloads
     the file when the menu is open, as `textMissing` does at
     `HerdrModel.qml:1163`.
   - `errorLine()` adds the hosts-file error and then the host reasons, joined
     with "; ", when `remote` is true.

   → verify by `node tests/ui-model.cjs` and `bash tests/shared-store.sh`
   Deps: 2
   Traps: assign new objects, or QML sees no change; the node tests extract
   functions by their two-space indentation; Quickshell 0.3.2 ignores `reload()`
   while a read is in flight
   Skills: none
4. Small fixes.
   - `HerdrModel.qml:672`: `error` counts as busy, so a prompt asks first.
     Case in `tests/ui-model.cjs`.
   - `Menu.qml:181`: split only at the first space, so a folder keeps its double
     spaces. Case in `tests/ui-menu.cjs`.
   - `bin/herdr-sessions:701`: copy the capped `session.json` into `RUN_DIR`,
     check the size of that copy and let jq read it, not the original. Case in
     `tests/herdr-sessions.sh`: an oversized file ending in newlines is skipped.
   - The seven `tests/*.sh` files: stop when `mktemp -d` fails.

   → verify by all suites under Tests
   Deps: 3
   Traps: none
   Skills: none
5. `README.md`, `manifest.json`, `.github/workflows/ci.yml:11`:
   - describe the host reasons and the `herdr.json` messages
   - version 1.6.1, or the next free patch version if #41 merges first
   - run `bash -n` over `bin/*` and `tests/*.sh`

   → verify by `for f in bin/* tests/*.sh; do bash -n "$f" || exit 1; done`
   Deps: 4
   Traps: CI has no `rg` and no Quickshell
   Skills: none

## Post-merge

1. Open the menu with one host switched off and confirm its reason shows. The
   installed plugin changes only when the owner updates the flake pin.

## Tests

Write each new case first and record it failing.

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
