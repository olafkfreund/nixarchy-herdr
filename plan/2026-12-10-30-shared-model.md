---
status: draft
issue: 30
spec: spec/2026-12-10-30-shared-model.md
tiers:
  1: standard  # pure move of collection code into a per-model component, no logic change; the whole node suite must stay green unchanged except extraction paths
  2: heavy     # shared singleton with demand/lifecycle across surfaces (concurrency-like shared state); no single check covers every surface interaction
  3: standard  # new node cases for demand and sharing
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

## Plan-level decisions

- **P1. Move first, without changing logic, by way of a component.** Step 1
  extracts the collection into `HerdrCollector.qml`, a plain component that each
  `HerdrModel` instantiates as `collector`. This is the spec's "move-first commit
  with no logic change": the behaviour is identical, with still one collection
  per model. Step 2 turns that component into the `HerdrStore` singleton and
  adds demand. That way the diff of step 2 is only the sharing logic.
- **P2. Counts for demand.** `pollInterval()` uses `blockedCount` and
  `workingCount`. Today these come from the surface's `rebuild()`. The store
  computes its own over local plus local-app sessions (the bar scope), so its
  poll rate does not depend on any one surface. Surfaces keep their own counts
  for display.
- **P3. Attention.** The store runs `updateAttention()` over everything it
  holds: local, app, and remote while collected. `blinking(session, agent)` stays
  keyed by `agentKey`, so every surface reads the same `attentionKey`.

## Steps

1. **Move (no logic change).** New file `HerdrCollector.qml`
   (rooted in an `Item` with `visible: false`, as `HerdrModel` is, so it can hold `Process` and `Timer` children). Move these from `HerdrModel.qml`:
   - **properties** (lines 80–195, collection only):
     - `localSessions`, `hostNames`, `hostSessions`, `hostState`;
     - `reachable`, `errorText`, `hiddenSessions`, `unreadableCount`, `pollGen`;
     - all the `app*` data and tuning properties (141–164);
     - `attentionKey`, `blinkExpired`, `wantingBefore`, `attentionPrimed`;
   - **functions**:
     - `refresh`, `storeResult` / `finishRun` / `complete` for the list and host
       processes;
     - `stateOfHost`, `applyHostPayload`, `applyPayload`, `applyHosts`,
       `parseHosts`, `pollInterval`;
     - `appStart`, `appLine`, `appRunList`, `appSubDown`, `nextBackoff`,
       `appSubExited`, `appSubStartFailed`, `applyAppList`;
     - `updateAttention`, and the blink `Timer` at line 1038;
   - **objects**:
     - the `hostsFile` `FileView`;
     - `hostPolls`, `listProc`, `appSubProc`, `appListProc`;
     - `appCoalesce`, `appWatchdog`, `appRetry`, `appBackoff`, `settleTimer`;
     - the poll `Timer` (1372–1507).

   The collector gets `property var view` (the owning model) for what it reads
   today through `root`: `opened`, `remote`, the counts, `rebuild()`.
   `HerdrModel` adds `HerdrCollector { id: collector; view: root }` and readonly
   aliases or bindings for every moved public property. Inside the model, calls
   become `collector.x()`.

   Tests: `session-actions.cjs` and `ui-model.cjs` extract functions from the
   concatenation of `HerdrModel.qml` and `HerdrCollector.qml`. Nothing else
   changes. `qml-load.sh` adds the new file.

   → verify: the full node suite, `tests/herdr-sessions.sh`,
   `tests/qml-load.sh`, and `tests/app-subscription.sh` all pass, with no test
   assertion changed (only extraction paths). On the host, `pgrep -c -f 'hc events'`
   is still one per surface, because the behaviour is unchanged.

   Traps:
   - A QML alias cannot point into a child's property before the child exists. Use
     `readonly property var x: collector.x` bindings, not aliases, for anything
     read during construction.
   - `Card.qml` and `Menu.qml` call model functions by name (`panel.refresh()`,
     …), so keep forwarding functions on the model for every moved function they
     call. Grep `panel\.` and `model\.` in `Card.qml`, `Menu.qml` and `Panel.qml`
     first.
   - Commit with `git commit -F -`.

2. **Share (heavy).**
   - Rename `HerdrCollector.qml` to `HerdrStore.qml`, add `pragma Singleton`, root
     `Singleton`, and register `singleton HerdrStore 1.0 HerdrStore.qml` in
     `qmldir`.
   - Replace `view` with consumers:

     ```qml
     property var consumers: ({})   // token -> {remote, opened}
     function attach(token, remote)
     function setOpened(token, opened)
     function detach(token)
     readonly property bool anyAttached, anyOpen, anyRemoteOpen  // recomputed on each change
     signal changed()  // emitted after every applier
     ```

   - Demand per the approved decisions. `refresh()` checks `anyOpen` and
     `anyRemoteOpen` instead of `opened` and `remote`.
   - When `anyRemoteOpen` changes:
     - to true: `hostState = {}`, mark in-flight host polls to restart, refresh;
     - to false: `pollGen++`, stop host polls.

     This is the remote half of today's `onOpenedChanged` (lines 1314–1340).
   - `appStart()` runs on the first attach. When the last consumer detaches, it
     stops the subscription and the timers.
   - Store counts per P2; attention per P3.
   - `HerdrModel`:
     - `Component.onCompleted` (1469): `HerdrStore.attach(ownerToken, remote)`;
     - `onOpenedChanged`: `HerdrStore.setOpened(ownerToken, opened)`. The view half
       stays: cursor, `closeConfirm`, `claimActions`, `actionError`;
     - `onDestruction`: `HerdrStore.detach(ownerToken)`;
     - `Connections { target: HerdrStore; function onChanged() { root.rebuild() } }`;
     - after attaching, run `rebuild()` once, so a new surface draws the current
       data at once.

   → verify: the node suite plus step 3's new cases; `tests/qml-load.sh`.

   Traps:
   - The `ownerToken` from `HerdrActions.register` is reused as the store token.
     It is unique per model.
   - A model destroyed while `opened` must still `detach`, or the store polls at
     3 s forever.
   - `settleTimer` (after an action) now refreshes the shared store. That is fine,
     and the other surfaces get the update as well.
   - `Menu.qml:17`'s comment is updated: the menu now shares the store, and still
     works without the bar widget.

3. **Tests for sharing** (`tests/session-actions.cjs`, a new section; use a
   fake store context built from `HerdrStore.qml`'s functions):
   - two attaches, then one `appStart` and one list process (count the starts on
     a fake `Process`);
   - a remote consumer: open starts host polls; closing the last remote stops them
     and bumps `pollGen`; a non-remote consumer opening starts none;
   - detaching the first-attached consumer keeps collection;
   - detaching the last stops the subscription;
   - one `applyAppList` updates `appErrors` and `appErrorCount`, seen by two
     models' bindings;
   - `pollInterval` follows `anyOpen` and the store counts.

   → verify: `node tests/session-actions.cjs` and the full suite.

4. **Live checks (microVM, `nixarchy-desktop`).** First check whether the
   template can run two outputs (QEMU `-device virtio-gpu` heads, or Hyprland
   `hyprctl output create headless`).
   - **With two outputs:**
     - `pgrep -c -f 'hc events'` is 1 with two bars and the menu open;
     - both badges change together on an OSC 7501 status change;
     - the menu's cursor and confirm are independent of the dropdown's;
     - removing one output (`hyprctl output remove`) keeps the other bar
       updating.
   - **With one output only:** the same checks with one bar plus the menu, and
     the limit recorded here.
   - Always:
     - the #34 config-error line still shows and clears;
     - Enter on an agent and the sub-agent peek still work;
     - a `herdr.json` host appears only in the menu, and there is no ssh after
       the menu closes (`pgrep -f 'herdr-sessions --host'` is empty);
     - the demo rows show.

   Record the results here, then stop and remove the VM.

   → verify: every item above is recorded with its evidence.

5. **`README.md`:** one sentence in the architecture or "How it works" part, saying
   that all bars and the menu share one collection.
   **`manifest.json`:** `1.5.0`.

   → verify: the full suite:

   ```bash
   for f in tests/*.cjs; do node "$f" || exit 1; done
   bash tests/herdr-sessions.sh
   shellcheck bin/herdr-sessions bin/herdr-menu-keys
   bash tests/qml-load.sh
   bash tests/app-subscription.sh
   ```

## Tests

- All existing node, shell and QML-load tests pass at the end of step 1 with only
  extraction changes, and at the end of step 2.
- The new sharing cases in step 3.
- The microVM checks in step 4. CI is green.

## Rollback

Revert the PR, which brings back one model per surface. The two commits (move,
share) can be reverted separately if only the sharing misbehaves.

## Review triage
