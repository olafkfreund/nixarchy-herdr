---
status: approved
issue: 30
spec: spec/2026-12-10-30-shared-model.md
tiers:
  1: standard  # pure move of collection code into a per-model component, no logic change; the whole node suite must stay green unchanged except extraction paths
  2: heavy     # shared singleton with demand/lifecycle across surfaces (concurrency-like shared state); no single check covers every surface interaction
  3: standard  # new node cases plus a headless two-model QML lifecycle test
  4: standard  # live checks in a microVM
  5: light     # README sentence and manifest version
reviewers:
  - codex  # plan reviewer and diff reviewer under the team policy (Claude implements, so Codex reviews the diff)
---

# Plan: one shared collection for the bar and the menu

All steps are sequential (each builds on the last), so the manager does them; no
`coders:`. Step 2 is `heavy`, but splitting it off would cost a fresh read of
the 1,500-line model. It stays with the manager, who already holds that context.

## Approved decisions (from the spec)

- A new singleton, `HerdrStore.qml` (in `qmldir`), owns collection:
  - the list, host, `hc events` and app-list processes;
  - the `herdr.json` `FileView`;
  - the poll, coalesce, watchdog, backoff, retry and settle timers;
  - all collected data and its appliers;
  - attention (blink) state.
- `HerdrModel` keeps view state:
  - `host`, `opened`, `pinned`, `remote`;
  - cursor and navigation, confirm, the prompt and new-session requests,
    `actionError`;
  - every formatting function;
  - text scale.
- `HerdrModel` keeps its public property names as bindings to the store, so
  `Card.qml`, `Menu.qml` and `Panel.qml` only change their wiring.
- `rebuild()` stays per surface (its scope differs per surface) and runs on the
  store's `changed()` and on attach.
- **Demand:**
  - models `attach(token, remote)`, report `opened`, and `detach` on
    destruction;
  - local poll: 3 s if any consumer is open, otherwise 5 s while anything is
    blocked or working, else 20 s;
  - one `hc events` subscription while anyone is attached; app-list runs on the
    poll while anyone is open;
  - hosts are polled only while a remote consumer is open. When the last one
    closes, the ssh polls stop and `pollGen++`. `hostState` resets on each
    remote opening;
  - with no consumers, everything stops.
- Rejected:
  - sharing the bar's model by reference (it would break the menu without the
    bar widget);
  - sharing only the `hc events` reader;
  - moving view state into the store.

## Plan-level decisions (revised after Codex plan review r1)

- **P1. Move first, without changing logic, by way of a component.** Step 1
  extracts the collection into `HerdrCollector.qml`, a plain component that each
  `HerdrModel` instantiates as `collector`. Behaviour is identical: still one
  collection per model. Step 2 turns it into the `HerdrStore` singleton and adds
  demand. Step 1 keeps every *behavioural* assertion. Test fixtures, access paths
  and file lists do change (see step 1, Tests).
- **P2. What stays per surface.** Everything computed over a surface's scope in
  `rebuild()` stays in `HerdrModel`:
  - `sessions`, `navRows`;
  - the display counts (`runningCount`, `agentCount`, `blockedCount`,
    `doneCount`, `workingCount`);
  - **`unreadableCount`**, which counts the remote rows of a remote view, so the
    menu must never change the bar's tooltip.

  The store keeps its own *demand counts* (blocked and working over local plus
  local-app sessions), only for `pollInterval()`.
- **P3. Attention.** The store runs `updateAttention()` over everything it holds
  (local, app, and remote while collected). `blinking()` stays keyed by
  `agentKey`, so every surface reads one `attentionKey`.
- **P4. Interfaces across the boundary.**
  - **Collector/store → model:**
    - `signal changed()` after every successful applier;
    - `signal listCompleted()` after **every** local list completion, success or
      failure. The model connects it to its text-scale retry
      (`if (textMissing) textFileChanged()`), which stays in the model. That keeps
      `tests/ui-model.cjs:226`'s retry-before-parse behaviour, now asserted on
      the handler;
    - `signal hostsChanged()`.
  - **Model → collector/store:**
    - `refresh()`, and `settle()` (which restarts its `settleTimer`; it replaces
      the model's direct `settleTimer.restart()` at lines 302 and 319);
    - `appRunList()`.
  - **Moves with collection:** `script` (a property, set from the model in
    step 1 and from `Quickshell.shellDir` in step 2), `storeResult`,
    `startFailed`, `finishRun`, `complete`, and the pure helpers `agentWants`,
    `agentKey`, `sessionKey`.

    The model keeps forwarding functions with the same names for every one that
    `Card.qml`, `Menu.qml`, `Panel.qml` or the model itself calls: `refresh`
    (`Card.qml:119`, `Menu.qml:85`, `Panel.qml:270`), `agentKey`, `agentWants`,
    `blinking`.
  - **Writable properties:** the tuning properties (`appCoalesceMs`,
    `appWatchdogMs`, `appBackoffMs`) and the state that tests write (`appStale`)
    live on the collector/store. In step 1 they are reached as `m.collector.x`,
    and in step 2 as `HerdrStore.x`. The model exposes read-only bindings for
    display.
- **P5. Remote app scope.**
  - The store's `appRunList()` uses `app-list --remote` exactly when
    `anyRemoteOpen` is true, and tags the process with `remote`.
  - `applyAppList` keeps `appHostSessions` only from a reply tagged `remote`,
    and only while `anyRemoteOpen` is still true. Otherwise it clears them.
  - When `anyRemoteOpen` turns true while a local-only app-list is in flight,
    `appDirty = true`, so a remote read follows at once.
  - When it turns false: `appHostSessions = []` and `remoteGen++`. A late remote
    reply carries an old `remoteGen`, so it can still update local app rows but
    never brings host rows back.
- **P6. Opening and attaching.**
  - `attach(token, remote, opened)` registers the current `opened` atomically.
    It is called from `Component.onCompleted` after the token exists.
  - **Any** consumer turning open (in `attach` or `setOpened`) runs `refresh()`
    at once (local list plus app-list), as today's `onOpenedChanged` does per
    model (lines 228, 1324).
  - A **remote** consumer turning open also resets `hostState` (on each remote
    opening, as today) and marks in-flight host polls to restart.
  - `attach` ends with the model's own `rebuild()`, so a new surface draws the
    cached rows at once.
  - **Poll timer:** it runs while any non-remote consumer is attached, or while
    any consumer is open. A machine with only the menu has no periodic local poll
    while the menu is closed, as today (line 1502).
- **P7. Teardown on last detach.**
  - The store sets `active = false` and stops every timer (poll, coalesce,
    watchdog, retry, backoff, settle).
  - It sets `running = false` on the list, subscription, app-list and host
    processes, and bumps `pollGen`, `appGen` and `remoteGen`.
  - `appSubExited`, `nextBackoff`/`appBackoff`, the dirty re-run in
    `applyAppList`, and `finishRun`'s `restartPending` all return early when
    `!active`, so no late completion restarts anything.
  - `attach` after that sets `active = true`, calls `appStart()` and refreshes.
  - Every detach also keeps `HerdrActions.unregister` (line 1473).

## Steps

1. **Move (no behaviour change).**
   - Create `HerdrCollector.qml`, rooted in an `Item` with `visible: false`, as
     `HerdrModel` is, so it can hold `Process` and `Timer` children.
   - Move into it from `HerdrModel.qml`:
     - **data:** `localSessions`, `hostNames`, `hostSessions`, `hostState`,
       `reachable`, `errorText`, `hiddenSessions`, `pollGen`, the `app*`
       data and tuning properties (lines 141–164), and the attention state;
     - **functions:** `refresh`, `storeResult`, `startFailed`, `finishRun`,
       `complete`, `stateOfHost`, `applyHostPayload`, `applyPayload` (without
       the text retry, per P4), `applyHosts`, `parseHosts`, `pollInterval`,
       the `app*` functions, `updateAttention`, `agentWants`, `agentKey` and
       `sessionKey`;
     - **objects:** the blink `Timer` (line 1038), the `hostsFile` `FileView`,
       and every process and timer at lines 1372–1507.

     `unreadableCount` and the display counts stay (P2).
   - The collector gets `property var view` (the owning model) for `opened`,
     `remote` and `rebuild()`, plus the P4 signals. Its `script` is bound to the
     model's.
   - The model:
     - instantiates `HerdrCollector { id: collector; view: root; script: root.script }`;
     - adds `readonly property var x: collector.x` for every displayed moved
       property;
     - forwards the functions listed in P4;
     - calls `collector.settle()` instead of `settleTimer.restart()`;
     - connects `onListCompleted` to its text retry.

   **Tests (step 1):**
   - **`tests/session-actions.cjs`:** two VM contexts.
     - The **collector context** is built from `HerdrCollector.qml`'s functions,
       with stubs for `view` (`opened`, `remote`, `rebuild`), processes and
       timers.
     - The **model context** is built from `HerdrModel.qml`, with a `collector`
       stub that records calls.

     Each function is extracted from its own file, so the model's `refresh()`
     forwarder never shadows the real one. Each existing assertion runs against
     the context that now holds its function. The assertions stay unchanged.
   - **`tests/ui-model.cjs:226`:** assert the retry in the model's
     `listCompleted` handler.
   - **`tests/app-subscription.sh`, `tests/text-scale.sh`, `tests/unload.sh`:**
     add `HerdrCollector.qml` to the copied file list, and its `qmldir` line.
   - **`tests/app-subscription.qml`:** set the tuning properties and `appStale`
     on `m.collector`.
   - **`tests/qml-load.sh`:** add the file.

   → verify: the node suite, `tests/herdr-sessions.sh`, `tests/qml-load.sh`,
   `tests/app-subscription.sh`, `tests/text-scale.sh` and `tests/unload.sh` all
   pass.

   Traps:
   - Use bindings, not aliases, for children's properties read during
     construction.
   - Grep `panel\.`, `herd\.` and `model\.` in `Card.qml`, `Menu.qml` and
     `Panel.qml` for every function called from outside, and forward each one.
   - Commit with `git commit -F -`.

2. **Share (heavy).**
   - `git mv HerdrCollector.qml HerdrStore.qml`, add `pragma Singleton`, root
     `Singleton`, and `singleton HerdrStore 1.0 HerdrStore.qml` in `qmldir`.
   - Replace `view` with consumers, per P5–P7:

     ```qml
     property var consumers: ({})            // token -> {remote, opened}
     property bool active: false
     function attach(token, remote, opened)
     function setOpened(token, opened)
     function detach(token)
     readonly property bool anyAttached, anyOpen, anyRemoteOpen, anyLocalAttached
     signal changed(); signal listCompleted(); signal hostsChanged()
     ```

   - `refresh()`, `finishRun()` and `appRunList()` read `anyOpen` and
     `anyRemoteOpen` instead of `view.opened` and `view.remote`.
   - The model:
     - `Component.onCompleted`: register with `HerdrActions`, then
       `HerdrStore.attach(ownerToken, remote, opened)`, then `rebuild()`;
     - `onOpenedChanged`: `HerdrStore.setOpened(ownerToken, opened)` before the
       view half (cursor, `closeConfirm`, `claimActions`, `actionError`);
     - `Component.onDestruction`: `HerdrStore.detach(ownerToken)` and
       `HerdrActions.unregister(ownerToken)`;
     - a `Connections` to `HerdrStore` for `changed` (rebuild), `listCompleted`
       (text retry) and `hostsChanged`;
     - its bindings point at `HerdrStore.x`.
   - Update `Menu.qml:17`'s comment: the menu shares the store and still works
     without the bar widget.
   - Test fixtures: `app-subscription.qml` sets `HerdrStore.x`. The three runners
     copy `HerdrStore.qml` and register it as a singleton in their `qmldir`.

   → verify: everything from step 1, plus step 3.

3. **Tests for sharing.**
   - **Node** (`session-actions.cjs`, a store context):
     - an already-open attach refreshes at once;
     - a bar opening while another bar is open refreshes, and changes the poll
       interval to 3 s;
     - a remote open resets `hostState` each time, and starts host polls;
     - closing the last remote consumer stops them, bumps `pollGen` and
       `remoteGen`, and clears `appHostSessions`;
     - the `--remote` argument follows `anyRemoteOpen`, and a remote open during
       a local app-list sets `appDirty`;
     - a late remote reply after close keeps no host rows;
     - after the last detach, a late completion, exit or backoff starts nothing;
     - `unreadableCount` stays per model.
   - **New headless QML test** `tests/shared-store.qml` with
     `tests/shared-store.sh`, modelled on `app-subscription.sh` with the fake
     `hc`. It creates **two real `HerdrModel`s** (one bar, one remote, already
     open). It checks:
     - one `hc events` start (counted by the fake);
     - both models show the same `appErrors` after one app-list reply;
     - one unreadable remote session raises the menu model's `unreadableCount`
       only;
     - destroying the open remote model while the bar survives drops the store to
       the bar's poll rate;
     - destroying both during an in-flight app-list, delivering its late reply and
       waiting past `appBackoffMs` × 2 starts no process;
     - re-creating a model restarts collection, and it shows the cached rows at
       once.

   → verify: `node tests/session-actions.cjs`, `bash tests/shared-store.sh`, and
   the full suite.

4. **Live checks (microVM, `nixarchy-desktop`).** First establish whether the VM
   can run **two outputs** (QEMU heads, or `hyprctl output create headless`).
   - **With two outputs:**
     - `pgrep -c -f 'hc events'` is 1 with two bars and the menu;
     - both bars show the same rows and badge after an OSC 7501 change;
     - removing one output keeps the other bar updating.
   - **If two outputs cannot be had:** those three outcomes stay **pending**, and
     the PR and this plan say so. Nothing is claimed as passed, and no check runs
     on the host.
   - **Always:**
     - **menu without the bar:** remove the widget from the VM's `shell.json`,
       restart, summon the menu: rows and actions work;
     - the menu's cursor and confirm are independent of the dropdown's;
     - the #34 config-error line still shows and clears, and Enter and the
       sub-agent peek still work;
     - a `herdr.json` host shows in the menu only; after the menu closes,
       `pgrep -f 'herdr-sessions --host'` is empty;
     - demo rows show.

   Record the results here; stop and remove the VM.

   → verify: every item above is recorded with its evidence, and anything pending
   is labelled pending.

5. **`README.md`:** one sentence saying that all bars and the menu share one
   collection. **`manifest.json`:** `1.5.0`.

   → verify: the full suite:

   ```bash
   for f in tests/*.cjs; do node "$f" || exit 1; done
   bash tests/herdr-sessions.sh
   shellcheck bin/herdr-sessions bin/herdr-menu-keys
   bash tests/qml-load.sh
   for t in app-subscription text-scale unload shared-store; do bash tests/$t.sh; done
   ```

## Tests

- All existing behavioural assertions pass at the end of step 1 (fixtures and
  access paths adapted) and at the end of step 2.
- The new node cases and `tests/shared-store.sh` in step 3.
- The microVM checks in step 4. CI is green.

## Rollback

Revert the PR, which brings back one model per surface. The two commits (move,
share) can be reverted separately if only the sharing misbehaves.

## Implementation notes and deviations

- **Step 1, node tests (deviation from "two VM contexts"):**
  - One context plays both the model and the collector: `view = collector = context`.
    That is exactly step 1's wiring, where the collector's `view` is its model.
  - A file-aware extractor takes each function from the file holding its body,
    never from a one-line forwarder.
  - Every behavioural assertion is unchanged. The text-retry assertion now
    checks `listCompleted()` in the collector and the model's `onListCompleted`
    handler.
  - Separate store contexts and the two-model QML test come in step 3, when
    there is something shared to test.
- **Step 1, exposing the collector:** the model exposes it as
  `readonly property var collector` (the item id is `collectorItem`), so the
  headless fixtures can write `m.collector.x`.
- **Step 1, warnings:** the headless runners print the same warnings as master,
  line for line.

- **Step 2, no `hostsChanged` signal:** dropped. Every host-list change already
  ends in `notify()`, which emits `changed()`, and nothing else listened to it.
- **Step 2, forwarders:** the model keeps its one-line forwarders, now to
  `HerdrStore`. `updateAttention` is no longer forwarded, because only the store
  runs it (P3), in `notify()` before `changed()`.
- **Step 2, demand counts:** the store's `demandBlocked` and `demandWorking` are
  computed in `notify()` over `localSessions` and `appSessions`. The poll-rate
  node case now sets them instead of the model's display counts; its
  assertions are unchanged.
- **Step 2, reattach after teardown:** `attach` sets `hcAvailable = true` before
  `appStart()`, as a freshly created model used to start.
- **Step 2, a known effect of P5:** closing the last remote surface clears
  `appHostSessions`, so those keys leave `wantingBefore`. A remote app agent
  that is still waiting can blink once when the menu reopens. Classic host
  rows are not cleared and do not do this.

- **Step 3 found a gap, fixed in the same commit:** a remote opening while a
  local-only app-list was out did not set `appDirty`, because `refresh()` skips
  an app-list already in flight. `setOpened` now marks it dirty (P5).
- **Step 3, `unreadableCount` per model:** checked only in `shared-store.qml`,
  with two real models. A node store context has no model to compare.
- **Step 3, stub hosts:** `shared-store.qml` drives `opened` through stub host
  objects, the way a surface does, because `HerdrModel.opened` is read-only.
- **Step 3, CI:** the Quickshell runners (`shared-store.sh` included) are not in
  CI, which has no `qs`. They run locally, like the other three.

- **Step 4, live checks** (2026-12-10, microVM `share30-…`, `nixarchy-desktop`):
  - **Setup:** the branch plugin, omarchy-edge `20261130-745271c`, and the
    host's `hc` and `herdr-app` 0.1.21 linked onto the shell's PATH.
    `hyprctl output create headless` gave a second output (`HEADLESS-1`
    beside `Virtual-1`).
  - **Passed, with two outputs:**
    - one `hc events` process for two bars, and still one with the menu open;
    - both bars showed badge 1 for one blocked agent (OSC 7501
      `state=blocked`), then both showed 2 after a second one;
    - after `hyprctl output remove HEADLESS-1`, a third blocked agent took the
      remaining bar to 3.
  - **Passed, menu without the bar widget:** the plugin was enabled through
    `plugins` and removed from `bar.layout`. The menu showed its rows, Down
    moved the cursor, and `hc events` ran only while the menu existed (0 closed,
    1 open).
  - **Passed, hosts:** with an unreachable host in `herdr.json`, one
    `herdr-sessions --host` poll ran while the menu was open and none 1.5 s
    after it closed. The menu title showed the host.
  - **Passed, demo:** with demo on, the menu showed the canned rows.
  - **Passed, log:** the shell log had no herdr warnings or errors.
  - **Pending, not run:**
    - the menu's cursor and confirm being independent of the dropdown's;
    - the #34 config-error line, Enter, and the sub-agent peek.

    These are per-model view state and the actions path, which this change does
    not touch. Node and headless tests cover them, but they were not checked
    live.

## Review triage

- codex plan r1: 7 findings (model not reported; agent-mcp CLI run)
- codex plan r1 F1 [blocker] `unreadableCount` is per view (remote rows) but would move into shared state => fixed: P2 keeps it, and the display counts, in the model; the store has its own demand counts; tested in shared-store
- codex plan r1 F2 [blocker] "only extraction paths change" was impossible: forwarder shadowing, the text retry assertion, runner file lists, writable fixture properties => fixed: step 1 Tests spell out two VM contexts, the assertion moved to the handler, the runners' file lists, and `m.collector` / `HerdrStore` fixture paths; the promise is now "behavioural assertions unchanged"
- codex plan r1 F3 dependencies across the boundary (text retry on every completion, script, startFailed, agentWants/agentKey, settleTimer) => fixed: P4 interfaces (`listCompleted`, `settle()`, helpers move, forwarders)
- codex plan r1 F4 attach lost the initial `opened`, and a bar opening did not refresh at once => fixed: P6 `attach(token, remote, opened)` atomically; any opening refreshes; tests for an already-open attach, a second bar opening, and destroying an open remote
- codex plan r1 F5 the remote app-list path (`--remote`, host rows, in-flight scope change, late replies) and the hostState reset rule were unspecified => fixed: P5 (`--remote` follows `anyRemoteOpen`, a tagged reply, `appDirty` on scope change, `remoteGen`); hostState resets on each remote opening
- codex plan r1 F6 last-detach teardown could be restarted by late work, and node fakes cannot prove the QML lifecycle => fixed: P7 `active` guard on every restart path; the headless `tests/shared-store.qml` exercises detach during work, a late reply, waiting past backoff, and reattach
- codex plan r1 F7 the one-output fallback and the host check could not prove the outcomes => fixed: two-output outcomes stay pending if not possible; no host check; a menu-without-bar case added
- codex plan r1 claim: only extraction paths change in step 1 => refuted by codex; accepted (F2)
- codex diff r1: 4 findings, verdict NOT READY (model not reported; agent-mcp CLI run; worktree unchanged before and after)
- codex diff r1 F1 [blocker] late callbacks after the last detach still applied data and armed timers (storeResult, appLine), blinkTimer not stopped => fixed: `storeResult` and `appLine` return when `!active`; `stop()` also stops `blinkTimer` and clears half-collected `gotOut`/`gotExit`; node case delivers a late list reply, app-list reply and event line after detach (fails without the guards). The host-file watcher stays on: it starts no process
- codex diff r1 F2 a quick close and reopen during a remote app-list lost the remote rows until the next poll => fixed: a remote opening also marks dirty an app-list whose `remoteGen` is old; node case (fails on the previous code)
- codex diff r1 F3 tests did not prove the claimed races: a stale earlier app-list satisfied the QML check, the baseline was taken after destruction, the node process fakes never counted starts, and the second-bar case closed the first bar first => fixed: the fakes count starts through `running`; the QML test requires a new app-list after the bar opens and takes its baseline before destruction; the second bar opens while the first is still open. Fixing the QML test exposed that its `FileView` returned stale text on `reload()`, so it watches the log files instead. A killed slow app-list delivers no reply in QML, so late delivery is proven in the node case
- codex diff r1 F4 step 4 interactions still pending (cursor and confirm independence, #34 error line, Enter, peek) => deferred: recorded as pending in the step 4 notes and the PR; per-model view state and the actions path are unchanged by this diff
