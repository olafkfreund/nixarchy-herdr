---
status: approved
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
  - Card.qml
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
- **O3.** Without jq, the script prints valid JSON that says so, whatever it was
  asked.
- **O4.** The menu names each failed host with its reason: login refused, host
  key problem, name not found, timed out, unreachable, or an unexpected answer.
  It also says when herdr is not installed there. The text wraps to at most
  three lines; issue #43 gives each host its own line.
- **O5.** A mistake in `herdr.json` is named in the menu, and valid hosts in the
  same file still work.
- **O6.** A `herdr.json` created while the shell runs is read on the open menu's
  next poll, and its hosts are asked no later than the poll after that.
- **O7.** The small fixes in step 4 hold.

## Design

- **Fixed reasons, never raw ssh text.** ssh's stderr goes to a private file in
  `RUN_DIR`. Only its first 4096 bytes are read, only when ssh exits 255, and
  only to pick one of our own messages. A banner or hostile text cannot reach
  the screen.
- **A remote answer is checked before it is used.** It must be an object with
  either `ok: true` and a `sessions` array, or `ok: false` and an error. A remote
  error is shown only if it is one of the messages this script's own `list` can
  give. Anything else is "unexpected output from <host>".
- **Order of checks, local and remote:** size, measured on the file before it is
  loaded into a variable, because `$(...)` drops trailing newlines; then the
  exit code; then an empty answer; then the shape.
- **"No herdr" is an answer, not a failure.** `list` without herdr returns
  `"ok":true,"missing":true`. Machines with only `hc` keep working.
- **Store state:** `hostError` (host to reason) and `hostsFileError`, next to
  the existing `hostState`. `hostState` keeps its values, so the title marks and
  `hostUnchecked` do not change. `hostError` is cleared wherever `hostState` is,
  including when the menu opens (`HerdrStore.qml:78`).
- **Where it shows:** the existing `errorLine()` in the menu only, after the
  current messages: the hosts-file mistake first, then failed hosts. The bar
  badge, bar panel and tooltip do not change. Issue #43 gives each host its own
  status line.
- **Only the list changes.** The "is unreachable" messages of focus, explain,
  new, prompt, kill and delete stay as they are.
- **Rejected:**
  - an ssh keepalive: 15 s cannot fire inside the list's 8 s limit, and the
    shared options would also change prompt, kill and delete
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
| O2 remote hosts work without local herdr | new case with coreutils, `hc`, `jq` and a fake ssh on PATH, returning one remote session | pre-merge |
| O3 valid JSON without jq | `list` and `--host -bad list` with coreutils but no jq, parsed by the real jq | pre-merge |
| O4 the menu names each failed host with its reason | one script case per reason; completion to `errorLine()` cases in `tests/session-actions.cjs` | pre-merge |
| O5 hosts-file mistakes are named | a file with good and bad names through `onLoaded`: the good host is polled, the menu shows the mistake, the bar does not | pre-merge |
| O6 a late hosts file is used | new headless run that starts without the file and counts polls | pre-merge |
| O7 small fixes hold | cases named in step 4 | pre-merge |

## Steps

1. `bin/herdr-sessions:54, 241-250, 616-623, 1577-1595`: honest local list.
   - Check for jq at the start of the main section, before `--host` is checked,
     and print its error as a fixed string. Every later `die` can then use jq.
   - Write the capped output of `herdr session list` to a file in `RUN_DIR` and
     keep herdr's exit code through `PIPESTATUS`.
   - Check in the order given in Design. Errors: "session list too large to read
     safely", "herdr did not answer in time" (124 or 137), "herdr session list
     failed (exit N)", "could not reach herdr" (empty), and "unexpected output
     from herdr" when `.sessions` is not an array.
   - In the dispatcher, test `$HOST` before looking for local herdr. Add
     `"missing":true` to the answer given when herdr is not installed.
   - Cases: each error; an oversized answer padded with newlines; remote list
     without local herdr; the hc-only local list still `ok`; demo mode never
     calls ssh.

   → verify by `bash tests/herdr-sessions.sh`
   Deps: none
   Traps: the file runs under `set -e`; `die` exits 0 by design; the script needs
   coreutils on PATH, so the no-jq cases must keep them; a cut-off pipe also ends
   non-zero, so size comes first
   Skills: none
2. `bin/herdr-sessions:815-840`: say why a host failed.
   - Send ssh's stderr to `$RUN_DIR/remote.err`, inside the same subshell as the
     existing `ulimit -f`, so its size on disk is limited too.
   - Add `ssh_reason <rc> <file>`, used only by `cmd_list_remote`:
     - 124 or 137: "<host> timed out"
     - 255 with "Host key verification failed": "<host>: host key not accepted"
     - 255 with "Permission denied": "<host>: ssh login refused"
     - 255 with "Could not resolve hostname": "<host>: name not found"
     - 255 with "timed out": "<host> timed out"
     - anything else non-zero: "<host> is unreachable"
   - Exit 0 with no output, or the wrong shape: "unexpected output from <host>".
   - Check the shape in jq before the rows are tagged with the host. Known remote
     errors become "<host>: <message>". `missing` passes through.
   - Cases: one per reason; a valid empty list; `sessions` as an object; text
     that is not JSON; a known and an unknown remote error; `missing`; oversized
     padded stdout; oversized stderr; an ssh child that keeps stderr open after
     its parent exits, which must not delay the answer.

   → verify by `bash tests/herdr-sessions.sh`, with the fake ssh extended by
   `FAKE_SSH_ERR` and `FAKE_SSH_OUT`
   Deps: 1
   Traps: write stderr to a file, never a pipe, because the ssh master stays
   alive for 60 s; case 5 (`tests/herdr-sessions.sh:386`) expects "unreachable"
   for an empty answer and changes on purpose; case 103's explain messages must
   not change
   Skills: none
3. `HerdrStore.qml:78, 312-347, 566-611`, `HerdrModel.qml:140, 849-855`,
   `Card.qml:273-282`: carry the reasons to the menu.
   - `complete()` passes a host's output on even when the script exits non-zero,
     and marks it failed.
   - `applyHostPayload` keeps the reason in `hostError[host]`, or "<host>: herdr
     is not installed" when `missing` is set. A good answer clears it, and so do
     removing the host and opening the menu.
   - `parseHosts` returns `{ hosts, error }`, and `onLoaded` hands each part on.
     `hosts` must be an array of strings. Errors: "herdr.json is not valid JSON",
     "herdr.json: hosts must be a list", "herdr.json: N host names not accepted".
     An empty or missing file is not an error.
   - On `onLoadFailed`, set `hostsMissing`. While it is set and `anyRemoteOpen`
     is true, `refresh()` reloads the file. A reload asked for during a read is
     queued and run when that read ends, on success or failure, as
     `textFileChanged` and `textFileLoaded` do (`HerdrModel.qml:913`).
   - `errorLine()` adds the hosts-file error and then the host reasons, joined
     with "; ", when `remote` is true.
   - `Card.qml`: the error line wraps, up to three lines.
   - Cases in `tests/session-actions.cjs`: a failure reaches `errorLine()`;
     recovery, removal and reopening clear it; an answer from an older poll is
     ignored; two failed hosts are both named; the bar's `errorLine()` stays
     clear. `parseHosts` cases in `tests/ui-model.cjs`. The wrap in
     `tests/ui-card.cjs`.
   - A second run of `tests/shared-store.sh` without a hosts file at the start:
     see the first read fail, create the file, count polls until the host is
     asked. Also edit the file during a read, close the menu before a read ends,
     and check that opening only the bar starts no reload and no ssh.

   → verify by `node tests/session-actions.cjs`, `node tests/ui-model.cjs`,
   `node tests/ui-card.cjs` and `bash tests/shared-store.sh`
   Deps: 2
   Traps: assign new objects, or QML sees no change; the node tests extract
   functions by their two-space indentation; Quickshell 0.3.2 ignores `reload()`
   while a read is in flight
   Skills: none
4. Small fixes.
   - `HerdrModel.qml:672`: `error` counts as busy, so a prompt asks first.
     Case in `tests/ui-model.cjs`.
   - `Menu.qml:181`: split only at the first space, so a folder keeps its double
     spaces. Case in `tests/legacy-menu.cjs`, which already covers `submitNew`.
   - `bin/herdr-sessions:701`: copy the capped `session.json` into `RUN_DIR`,
     check the size of that copy and let jq read it, not the original. Case in
     `tests/herdr-sessions.sh`: with an oversized file ending in newlines, the
     stopped session is still listed, without saved labels.
   - `tests/herdr-sessions.sh:15`: stop when `mktemp -d` fails. The other suites
     already do, through `set -e`.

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

- Step 3: the late-file run is its own file, `tests/late-hosts.qml`, started by
  `tests/shared-store.sh`.
- Step 3: `tests/ui-model.cjs:124` was meant to check that the text-size file is
  watched, but matched the hosts file's line. It now names the right handler.
- Step 3: a hosts-file change queued during a read was never read, because
  Quickshell ignores a `reload()` made inside the FileView's own handler. The
  text-size code this step copied (`HerdrModel.qml`, `textFileLoaded`) had the
  same fault since 1.x, so both are fixed the same way.
- Step 3: the hidden-sessions notice stays first and the hosts follow it, and the
  error line wraps only in the menu, as the design says.
- Step 3: a host named like something every JavaScript object has, for example
  `constructor`, is not accepted.
- Evidence for the script suite comes from running it in independent parts at
  the same time. The case names were compared with a full serial run.

## Evidence

- 1 red: `bash tests/herdr-sessions.sh` → 15 cases of 104 and 105 FAIL before the fix
- 1: `bash tests/herdr-sessions.sh` → 314 ok, 0 FAIL
- 2 red: `bash tests/herdr-sessions.sh` → 10 cases of 106 and case 5 FAIL before the fix
- 2: `bash tests/herdr-sessions.sh` → 314 ok, 0 FAIL
- 3 red: `node tests/session-actions.cjs` → "Missing function: hostsLoaded"; `node tests/ui-card.cjs` → "the error line wraps to three lines"
- 3: `node tests/session-actions.cjs`, `node tests/ui-model.cjs`, `node tests/ui-card.cjs` → exit 0
- 3: `bash tests/shared-store.sh` → exit 0, with the three late-hosts PASS lines
- 3 red: `bash tests/text-scale.sh` with the old `HerdrModel.qml` → "FAIL: the queued read never ended"
- 3: `bash tests/text-scale.sh`, `bash tests/shared-store.sh` → exit 0 at 4818dbb
- 4 red: `node tests/ui-model.cjs` → "AssertionError: error"; `node tests/legacy-menu.cjs` → "a folder keeps its double spaces"; `bash tests/herdr-sessions.sh` → FAIL 107 an oversized file
- 4: `bash tests/herdr-sessions.sh` → 316 ok, 0 FAIL; all eight `tests/*.cjs` and six QML harnesses exit 0
- 5: `for f in bin/* tests/*.sh; do bash -n "$f" || exit 1; done` → exit 0
- O1: `bash tests/herdr-sessions.sh` → every 104 case ok
- O2: `bash tests/herdr-sessions.sh` → "105 remote list without local herdr" ok
- O3: `bash tests/herdr-sessions.sh` → the five "104 no jq" cases ok

- O4: `node tests/session-actions.cjs` → "a failed host says why, and stops saying it"
- O5: `node tests/session-actions.cjs` → "herdr.json mistakes are named, and a late file is read"
- O6: `bash tests/shared-store.sh` → "a late herdr.json is read, and its host asked, within two polls"
- O7: `bash tests/herdr-sessions.sh`, `node tests/ui-model.cjs`, `node tests/legacy-menu.cjs` → pass

## Review triage

Codex (`gpt-6.2-astra`, medium) reviewed the first draft on 2026-12-30: NOT
READY. The manager reproduced F1, F4 and F5 and confirmed the rest by reading.

- codex r1: 7 findings
- codex r1 F1 [blocker] a remote answer with `sessions` as an object becomes an empty list, and any remote error text would be shown => fixed (plan/2026-12-30-42-honest-errors.md)
- codex r1 F2 [blocker] no test proves a late hosts file is used, and the polls are not counted => fixed (plan/2026-12-30-42-honest-errors.md)
- codex r1 F3 the path from a failed poll to the menu is not tested, and reopening kept old reasons => fixed (plan/2026-12-30-42-honest-errors.md)
- codex r1 F4 errors raised before the jq check are still invalid JSON => fixed (plan/2026-12-30-42-honest-errors.md)
- codex r1 F5 the size check misses trailing newlines, and the order of checks was not stated => fixed (plan/2026-12-30-42-honest-errors.md)
- codex r1 F6 the ssh keepalive cannot help the list and would change other actions => fixed (plan/2026-12-30-42-honest-errors.md)
- codex r1 F7 six suites already stop when mktemp fails, and the oversized session case was unclear => fixed (plan/2026-12-30-42-honest-errors.md)

Codex (`gpt-6.2-astra`, medium) reviewed the diff at 303c802 on 2026-12-30: NOT
READY. It could not run the suites that need temporary files. The manager ran
them all.

- codex-diff r1: 6 findings
- codex-diff r1 F1 a host called `constructor` shows an error that is not one => fixed (4818dbb)
- codex-diff r1 F2 a reason that only starts with the host's letters is shown without the host => fixed (4818dbb)
- codex-diff r1 F3 a host problem hides the "sessions not shown" notice => fixed (4818dbb)
- codex-diff r1 F4 no test polls a good host from a file that also has a bad name => fixed (4818dbb)
- codex-diff r1 F5 the test for a change during a read did not make the two overlap => fixed (4818dbb)
- codex-diff r1 F6 the error line also wrapped in the bar panel => fixed (4818dbb)
