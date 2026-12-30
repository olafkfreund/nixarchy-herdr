// Run with: node tests/session-actions.cjs
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const modelSource = fs.readFileSync(`${__dirname}/../HerdrModel.qml`, 'utf8');
const collectorSource = fs.readFileSync(`${__dirname}/../HerdrStore.qml`, 'utf8');
// Collection lives in HerdrStore.qml; the model forwards to it in one line.
// A function is taken from the file holding its body, never from a forwarder.
const source = modelSource + '\n' + collectorSource;
const fnSource = (name) => {
  for (const src of [collectorSource, modelSource]) {
    const m = src.match(new RegExp('  function ' + name + '\\([^)]*\\) \\{\\n[^]*?\\n  \\}'))
      || src.match(new RegExp('  function ' + name + '\\([^)]*\\) \\{(?! return HerdrStore\\.)[^\\n]*\\}'));
    if (m) return m;
  }
  return null;
};
const actionsSource = fs.readFileSync(`${__dirname}/../HerdrActions.qml`, 'utf8');
const token = { remote: true };
const actions = { owners: [], unclaimed: { menu: { action: null, kill: null } }, release() {} };
vm.createContext(actions);
for (const name of ['entry', 'slot', 'start', 'storeResult', 'startFailed', 'parseResult', 'finishRun', 'keepForMenu', 'claimMenu']) {
  const match = actionsSource.match(new RegExp('  function ' + name + '\\([^]*?\\n  \\}'));
  assert.ok(match, `Missing HerdrActions function: ${name}`);
  vm.runInContext(match[0], actions);
}
const context = { root: { script: 'herdr-sessions' }, ownerToken: token, dismiss() {},
                  activeCard: null, confirmTarget: null, confirmAction: '', confirmOpen: false,
                  sessions: [], hostState: { razer: 'ok', p620: 'ok' }, actionError: '',
                  settleTimer: { restart() {} }, actionFinished() {},
                  confirmAgent: null, appSessions: [], appHostSessions: [], appMachines: [], appStale: false,
                  appErrors: [], appErrorCount: 0, hostError: {}, hostsFileError: '', hostsMissing: false,
                  settingsMissing: false, settingsError: '', settings: { notify: 'off', refresh: 'normal', motion: 'system' }, alertFor() {},
                  listed: true, appListed: true, herdrMissing: false,
                  hcAvailable: true, blockedCount: 0, doneCount: 0, workingCount: 0,
                  blinkTimer: { restart() {}, stop() {} }, textMissing: false,
                  explainKey: '', explainText: '', explainPending: false, explainGen: 0, explainRun: null, explainPeek: false, peekNote: '',
                  explainRunner: { runs: [], createObject(parent, props) {
                    const run = { ...props, out: '', code: 0, gotOut: false, gotExit: false, done: false,
                                  running: false, destroyed: false, destroy() { this.destroyed = true; } };
                    this.runs.push(run); return run; } } };
// What a case puts in `sessions` by hand is the whole list, unless a filter is on.
{
  let shown = [];
  context.allSessions = []; context.filterText = '';
  Object.defineProperty(context, 'sessions', { get: () => shown,
    set(v) { shown = v; if (context.filterText === '') context.allSessions = v; } });
}
const resetSlots = () => {
  const pair = { token, alive: true,
    action: { kind: 'action', owner: token, running: false, meta: {} },
    kill: { kind: 'kill', owner: token, running: false, meta: {} } };
  actions.owners = [pair];
  actions.unclaimed = { menu: { action: null, kill: null } };
};
resetSlots();
context.HerdrActions = {
  start: (...args) => actions.start(...args),
  slot: (...args) => actions.slot(...args),
  claimMenu: () => actions.claimMenu(),
  keepForMenu: (...args) => actions.keepForMenu(...args),
};
for (const [prop, kind] of [['actionProc', 'action'], ['killProc', 'kill']]) {
  Object.defineProperty(context, prop, {
    get: () => actions.owners[0][kind],
    set: (proc) => { Object.assign(proc, { kind, owner: token, meta: proc.meta || {} }); actions.owners[0][kind] = proc; },
  });
}
for (const [prop, kind, key] of [
  ['actionName', 'action', 'actionName'], ['actionDismiss', 'action', 'actionDismiss'],
  ['pendingKey', 'action', 'pendingKey'], ['killPendingKey', 'kill', 'killPendingKey'],
  ['killSessionRef', 'kill', 'session'], ['killAgentRef', 'kill', 'agent'],
]) Object.defineProperty(context, prop, { get: () => actions.owners[0][kind].meta[key] || (key === 'actionDismiss' ? false : '') });
actions.finished = (owner, kind, meta, result) => { if (owner === token) context.onResult(kind, meta, result); };
const appMark = source.match(/readonly property bool appMark: (.+)/);
assert.ok(appMark, 'Missing appMark property');
Object.defineProperty(context, 'appMark', { get() { return vm.runInContext(appMark[1], context); } });
context.root.urgent = 'URGENT'; context.root.finished = 'GREEN'; context.root.working = 'AMBER';
// One context plays the model and the shared store (#30): one surface attached,
// so the store's demand follows this model's opened/remote.
context.HerdrStore = context; context.active = true; context.remoteGen = 0;
for (const [name, get] of [['anyOpen', () => context.opened],
                           ['anyRemoteOpen', () => context.remote && context.opened],
                           ['anyRemoteAttached', () => context.remote],
                           ['anyLocalAttached', () => !context.remote]])
  Object.defineProperty(context, name, { get, configurable: true });
context.listCompleted = () => { if (context.textMissing) context.textFileChanged(); };
context.changed = () => context.rebuild();
vm.createContext(context);
for (const name of ['validName', 'validPane', 'run', 'openSession', 'focusAgent',
                    'removeSession', 'killSession', 'askKill', 'askDelete', 'ask',
                    'closeConfirm', 'confirmPending', 'sessionKey', 'agentKey', 'agentWants',
                    'blinking', 'updateAttention', 'refresh', 'applyHostPayload',
                    'launch', 'storeResult', 'complete', 'onResult', 'claimActions', 'hostUnchecked', 'stateOfHost',
                    'sessionLabel', 'rowKey', 'navRowsFor', 'rowAt', 'sessionAt', 'rebuild',
                    'bestRow', 'attentionRank', 'agentAt', 'priority',
                    'moveCursor', 'cursorToAgent', 'cursorToSession',
                    'applyHosts', 'applyPayload', 'tooltipText', 'cleanTitle', 'pollInterval',
                    'newSession', 'hostWord', 'hostLines', 'hostsSpoken', 'emptyText', 'countLabel', 'startFailed', 'finishRun',
                    'validHcAddress', 'requestNew', 'requestPrompt', 'requestInterrupt',
                    'askKillAgent', 'appKill', 'newAppSpace', 'appStart', 'appLine',
                    'appRunList', 'appSubDown', 'appSubExited', 'appSubStartFailed',
                    'applyAppList', 'appMachineState', 'appRowStale', 'appRowNotLive',
                    'appLaunch', 'confirmMessage', 'subtitleFor', 'agentNote', 'agentColor',
                    'activateCursor', 'errorLine', 'badgeColor', 'nextBackoff', 'appConfigLine',
                    'settle', 'notify', 'requestExplain', 'requestPeek', 'startExplain', 'stopExplainRun', 'peekTime', 'applyPeek', 'explainStore', 'explainStartFailed',
                    'endExplainRun', 'applyExplain', 'hideExplain', 'syncExplain',
                    'validHostName', 'parseHosts', 'hostsLoaded', 'hostsReload', 'hostReason',
                    'agentPlace', 'filterRows', 'setFilter', 'filterNote', 'hiddenByFilter', 'agentCalls', 'statusMark', 'jumpCursor']) {
  const match = fnSource(name);
  assert.ok(match, `Missing function: ${name}`);
  vm.runInContext(match[0], context);
}

const real = { rebuild: context.rebuild, applyHostPayload: context.applyHostPayload, complete: context.complete };
const pollStoreResult = context.storeResult;
const pollStartFailed = context.startFailed;
context.storeResult = (proc, which, value) =>
  proc.kind === 'action' || proc.kind === 'kill' ? actions.storeResult(proc, which, value) : pollStoreResult(proc, which, value);
context.startFailed = (proc) =>
  proc.kind === 'action' || proc.kind === 'kill' ? actions.startFailed(proc) : pollStartFailed(proc);
for (const host of [undefined, '', 'razer', 'p620']) {
  for (const name of ['same-name', 'default']) {
    const session = { name, host, running: true, isDefault: name === 'default' };
    const prefix = ['herdr-sessions', ...(host ? ['--host', host] : [])];
    const cases = [
      ['open', () => context.openSession(session)],
      ['focus', () => context.focusAgent(session, { pane: 'w1:p2' }), 'w1:p2'],
      ['open', () => context.focusAgent(session, { pane: '' })],
      ['kill', () => context.killSession(session)],
    ];
    if (!session.isDefault) cases.push(['delete', () => context.removeSession({ ...session, running: false })]);
    for (const [action, invoke, pane] of cases) {
      context.actionProc = { running: false };
      context.killProc = { running: false };
      invoke();
      const proc = action === 'kill' ? context.killProc : context.actionProc;
      assert.deepEqual(Array.from(proc.command),
        [...prefix, action, name, ...(pane ? [pane] : [])]);
      assert.equal(proc.running, true);
      assert.equal((action === 'kill' ? context.actionProc : context.killProc).running, false);
    }
  }
}
{
  const saved = [context.appStale, context.hcAvailable, context.doneCount];
  context.doneCount = 2; context.appStale = false;
  assert.equal(context.badgeColor(), 'GREEN');
  context.appStale = true;
  assert.equal(context.badgeColor(), 'URGENT', 'stale is never green');
  context.doneCount = 0;
  assert.equal(context.badgeColor(), 'URGENT', 'stale with no agents');
  context.hcAvailable = false;
  assert.equal(context.badgeColor(), 'AMBER', 'no hc, no mark');
  [context.appStale, context.hcAvailable, context.doneCount] = saved;
}
console.log('PASS: local and remote open, focus, fallback, kill and delete routing');

// A session name is only unique on its own host. Keyed by name alone, acting
// on the local "3" dimmed razer's "3" too, and razer's agent asking blinked
// the local one.
{
  const local = { name: '3' };
  const remote = { name: '3', host: 'razer' };
  assert.notEqual(context.sessionKey(local), context.sessionKey(remote));

  context.actionProc = { running: false };
  context.run('open', local);
  assert.equal(context.pendingKey, context.sessionKey(local));
  assert.notEqual(context.pendingKey, context.sessionKey(remote));

  // updateAttention and blinking read their state through root.
  Object.assign(context.root, { agentKey: context.agentKey, agentWants: context.agentWants,
                                attentionKey: '', wantingBefore: {}, attentionPrimed: true });
  context.updateAttention([{ ...remote, agentList: [{ pane: 'w1:p1', status: 'blocked' }] },
                           { ...local, agentList: [{ pane: 'w1:p1', status: 'working' }] }]);
  assert.equal(context.blinking(remote, { pane: 'w1:p1' }), true);
  assert.equal(context.blinking(local, { pane: 'w1:p1' }), false);
}
console.log('PASS: dimming and blinking tell the same name on two hosts apart');

// Deleting a stopped session asks first, and runs only once confirmed.
for (const host of [undefined, 'razer']) {
  const session = { name: 'gone', host, running: false, isDefault: false };
  context.actionProc = { running: false };
  context.sessions = [session];
  context.askDelete(session);
  assert.equal(context.actionProc.running, false, 'askDelete must not delete anything yet');
  assert.equal(context.confirmOpen, true, 'askDelete must open the dialog');
  assert.equal(context.confirmAction, 'delete');
  context.confirmPending();
  assert.deepEqual(Array.from(context.actionProc.command),
    ['herdr-sessions', ...(host ? ['--host', host] : []), 'delete', 'gone']);
  assert.equal(context.confirmOpen, false, 'confirming must close the dialog');
}
console.log('PASS: delete asks first, then deletes on confirm');

// Every route that destroys a stopped session goes through the confirm
// dialog. A source assertion, because a behaviour case could only fail with
// "missing function", which proves nothing about the keys and buttons a user
// actually presses.
{
  const card = fs.readFileSync(`${__dirname}/../Card.qml`, 'utf8');
  const routes = {
    'Card.qml onDeleteRequested': card.match(/onDeleteRequested: \{[^]*?\n  \}/),
    'Card.qml trash button': card.match(/iconText: panel\.iconTrash[^]*?onClicked: [^\n]*/),
  };
  for (const [what, match] of Object.entries(routes)) {
    assert.ok(match, `Missing route: ${what}`);
    assert.match(match[0], /askDelete/, `${what} must ask before deleting`);
    assert.doesNotMatch(match[0], /\bremoveSession\b/, `${what} deletes without asking`);
  }
}
console.log('PASS: every route that deletes a session asks first');

// A delete herdr refused is reported as refused. `|| true` on herdr's own
// command reported {"ok":true} for a session that was still there, and the
// panel's only symptom was a row that did not go away.
{
  const os = require('node:os');
  const cp = require('node:child_process');
  const stub = fs.mkdtempSync(`${os.tmpdir()}/herdr-stub-`);
  fs.writeFileSync(`${stub}/herdr`, '#!/bin/sh\necho "no such session: gone" >&2\nexit 1\n', { mode: 0o755 });
  const out = cp.execFileSync('bash', [`${__dirname}/../bin/herdr-sessions`, 'delete', 'gone'],
    { env: { ...process.env, PATH: `${stub}:${process.env.PATH}` }, encoding: 'utf8' });
  fs.rmSync(stub, { recursive: true, force: true });
  const data = JSON.parse(out);
  assert.equal(data.ok, false, `a refused delete must not report ok, got: ${out.trim()}`);
  assert.match(data.error, /no such session: gone/);
}
console.log("PASS: a delete herdr refused keeps herdr's reason");

// A closed menu reaches no other machine. The poll timer stopped, but the
// settle timer after an action still called refresh(), which started an ssh
// per host, and an answer that landed after closing was still applied.
{
  let started = 0;
  Object.assign(context, {
    remote: true, opened: false, listProc: { running: true },
    hostPolls: { count: 1, objectAt: () => ({ running: false, start() { started++; } }) },
    hostSessions: {}, hostState: { h1: 'ok' }, rebuild() {},
  });
  context.refresh();
  assert.equal(started, 0, 'refresh must not poll hosts while the menu is closed');
  context.applyHostPayload('h1', '');
  assert.equal(context.hostState.h1, 'ok', 'a late answer must not be applied while closed');
}
console.log('PASS: no host polling while the menu is closed');

// Where an agent sits: the workspace, then the tab, whichever exist.
{
  for (const name of ['agentPlace', 'themeColor']) {
    const match = fnSource(name);
    assert.ok(match, `Missing function: ${name}`);
    vm.runInContext(match[0], context);
  }
  assert.equal(context.agentPlace({ workspace: 'w', tab: 't' }), 'w  ·  t');
  assert.equal(context.agentPlace({ workspace: 'w' }), 'w');
  assert.equal(context.agentPlace({ tab: 't' }), 't');
  assert.equal(context.agentPlace({}), '');
  assert.equal(context.agentPlace(null), '');
}
console.log('PASS: agentPlace names the workspace and tab that exist');

// A theme colour only goes through flatColor when the theme sets one.
{
  const calls = [];
  context.Color = { pick: () => '', flatColor: (...args) => { calls.push(args); return 'flat'; } };
  context.Commons = { Color: context.Color }; // Commons.Color since Qt 6.12 (olafkfreund/nixarchy#1381)
  assert.equal(context.themeColor('herdr.done', '#5FA46B'), '#5FA46B');
  assert.equal(calls.length, 0, 'flatColor must not be called when the theme sets nothing');
  context.Color.pick = () => 'accent';
  assert.equal(context.themeColor('herdr.done', '#5FA46B'), 'flat');
  assert.deepEqual(calls, [['accent', '#5FA46B']]);
}
console.log('PASS: themeColor falls back unless the theme names a colour');

// Everything below drives the model's logic with stub processes. `fresh` gives
// every case a clean slate.
const fresh = () => {
  resetSlots();
  Object.assign(context, real);
  Object.assign(context, {
    actionProc: { running: false, kind: 'action' }, killProc: { running: false, kind: 'kill' },
    actionError: '',
    filterText: '', hostState: { razer: 'ok' }, hostNames: [], hostSessions: {}, sessions: [], localSessions: [],
    remote: true, opened: true, pollGen: 0, cursor: -1, cursorPlaced: false,
    reachable: true, errorText: '', hiddenSessions: 0, unreadableCount: 0,
    runningCount: 0, blockedCount: 0, workingCount: 0, doneCount: 0, agentCount: 0,
    confirmOpen: false, confirmTarget: null, confirmAction: '',
  });
  context.dismissed = 0; context.finished = [];
  context.dismiss = () => { context.dismissed++; };
  context.actionFinished = (a, ok) => context.finished.push([a, ok]);
  context.showRow = () => {};
  context.root.agentKey = context.agentKey; context.root.agentWants = context.agentWants;
  Object.assign(context.root, { attentionKey: '', wantingBefore: {}, attentionPrimed: true });
  context.attentionKey = ''; context.wantingBefore = {}; context.attentionPrimed = true;
};
Object.defineProperty(context, 'navRows', { get: () => context.navRowsFor(context.sessions), configurable: true });
const sess = (name, ...panes) => ({ name, running: true,
  agentList: panes.map((p) => ({ pane: p, status: 'idle' })) });
const finish = (proc, out, code) => {
  proc.running = false;
  context.storeResult(proc, 'out', out); context.storeResult(proc, 'exit', code);
};

{
  fresh();
  assert.equal(context.run('open', sess('a')), true);
  assert.equal(context.run('focus', sess('a'), 'w1:p1'), false);
  assert.equal(context.actionError, 'busy: open is still running');
  assert.equal(context.newSession('', 'b'), false);
  assert.equal(context.newSession('', 'bad name'), false);
  assert.equal(context.actionError, 'not a valid session name');
}
console.log('PASS: a second action says busy, an invalid name says so');

{
  fresh();
  context.run('open', sess('a'));
  context.killSession(sess('a'));
  assert.equal(context.killProc.running, true, 'kill runs while another action is busy');
  assert.equal(context.actionError, '');
}
console.log('PASS: kill is not blocked by a running action');

for (const order of [['out', 'exit'], ['exit', 'out']]) {
  fresh();
  let calls = 0;
  const realResult = context.onResult;
  context.onResult = () => { calls++; };
  const proc = context.actionProc;
  proc.open = true;
  for (const which of order) context.storeResult(proc, which, which === 'out' ? '{}' : 0);
  context.onResult = realResult;
  assert.equal(calls, 1, `action must complete once, order ${order}`);
}
console.log('PASS: action completes once in either signal order');

// Quickshell 0.3.2 reports a command that cannot start only by `running`
// going false: no stdout, no exit. That run must still complete, once.
{
  fresh();
  context.newSession('', 'b');
  assert.equal(context.actionProc.open, true);
  context.actionProc.running = false;            // the start failed
  assert.equal(context.run('open', sess('a')), false, 'an open run is still busy');
  context.startFailed(context.actionProc);
  context.startFailed(context.actionProc);       // a second runningChanged is ignored
  assert.deepEqual(context.finished, [['new', false]]);
  assert.equal(context.actionError, 'could not start herdr-sessions');
  assert.equal(context.actionProc.open, false);
  assert.equal(context.run('open', sess('a')), true, 'the next action can start');
  // A normal finish completes first, so the runningChanged after it does nothing.
  context.storeResult(context.actionProc, 'out', '{"ok":true}');
  context.storeResult(context.actionProc, 'exit', 0);
  context.startFailed(context.actionProc);
  assert.deepEqual(context.finished, [['new', false], ['open', true]]);
}
console.log('PASS: a run that fails to start completes once, as a failure');

{
  fresh();
  context.run('open', sess('a'), undefined, true);
  finish(context.actionProc, '{"ok":true}', 1);
  assert.equal(context.dismissed, 0, 'ok:true with exit 1 is a failure');
  assert.match(context.actionError, /exited with code 1/);
  assert.equal(JSON.stringify(context.finished), '[["open",false]]');

  context.run('open', sess('a'), undefined, true);
  finish(context.actionProc, '{"ok":true}', 0);
  assert.equal(context.dismissed, 1);
  assert.equal(context.actionError, '');

  context.pinned = true;
  // dismiss() itself is a no-op when pinned; the model only calls it on success.
  context.run('open', sess('a'));
  finish(context.actionProc, '{"ok":true}', 0);
  assert.equal(context.dismissed, 1, 'an action that does not ask to dismiss does not');
}
console.log('PASS: a failed run does not dismiss; a successful one does once');

{
  const dismiss = source.match(/  function dismiss\([^]*?\n  \}/)[0];
  const ctx = { pinned: true, closed: 0 };
  ctx.close = () => { ctx.closed++; };
  vm.createContext(ctx); vm.runInContext(dismiss, ctx);
  ctx.dismiss(); assert.equal(ctx.closed, 0, 'pinned panel stays');
  ctx.pinned = false; ctx.dismiss(); assert.equal(ctx.closed, 1);
}
console.log('PASS: a pinned panel is not dismissed');

{
  fresh();
  context.run('open', sess('a'));
  finish(context.actionProc, '{"ok":true}', 0);
  assert.equal(JSON.stringify(context.finished), '[["open",true]]', 'the action emits');
  fresh();
  context.killSession(sess('a'));
  finish(Object.assign(context.killProc, { kind: 'kill' }), '{"ok":false,"error":"nope"}', 0);
  assert.equal(context.actionError, 'nope');
  finish({ kind: 'list' }, '{"ok":true,"sessions":[]}', 0);
  finish({ kind: 'host', gen: 0, modelData: 'razer' }, '{"ok":true,"sessions":[]}', 0);
  assert.equal(context.finished.length, 0, 'kill and polls never emit actionFinished');
  assert.equal(context.actionError, 'nope', 'a list or poll completion leaves the action error');
}
console.log('PASS: actionFinished is only for actionProc');

{
  fresh();
  context.sessions = [{ name: 'a', running: true, agentList: [] }];
  context.localSessions = [{ name: 'a', running: true, agentList: [] }];
  context.actionError = 'kept';
  context.rebuild();
  context.applyPayload('{"ok":true,"sessions":[]}', 0);
  assert.equal(context.actionError, 'kept', 'a refresh leaves the action error alone');
}
console.log('PASS: actionError survives a refresh');

{
  fresh();
  const a = sess('a', 'w1:p1', 'w1:p2'), b = sess('b', 'w2:p1');
  context.localSessions = [a, b]; context.rebuild();
  context.cursor = 2; // b's agent
  context.cursorPlaced = true;
  context.localSessions = [b, a]; context.rebuild();
  assert.equal(context.cursor, 0, 'the cursor follows b to the top');
  // an unknown key falls back to the clamped old index
  context.cursor = 2; context.localSessions = [b]; context.rebuild();
  assert.equal(context.cursor, 0);
}
console.log('PASS: a re-sort keeps the cursor on the same row');

{
  fresh();
  const a = sess('a', 'w1:p1'), b = sess('b', 'w2:p1');
  b.agentList[0].status = 'blocked';
  context.localSessions = [a, b];
  context.sessions = [a, b]; // the list from before the first poll answers
  context.moveCursor(1);
  assert.equal(context.cursorPlaced, true);
  context.moveCursor(1);
  const moved = context.cursor;
  context.rebuild();
  assert.equal(context.cursor, moved, 'rebuild must not drag the cursor to the best row');
}
console.log('PASS: moving before the first poll survives rebuild');

{
  fresh();
  const target = { name: 'gone', running: false };
  context.sessions = [{ name: 'gone', running: true }];
  context.confirmTarget = target; context.confirmAction = 'delete';
  context.confirmPending();
  assert.equal(context.actionProc.running, false);
  assert.equal(context.actionError, 'gone changed; nothing done');
  context.sessions = [];
  context.confirmTarget = { name: 'x', running: true }; context.confirmAction = 'kill';
  context.confirmPending();
  assert.equal(context.killProc.running, false);
}
console.log('PASS: confirm on a changed session does nothing');

{
  fresh();
  context.hostState = {};
  const s = { name: 'x', host: 'razer', running: true };
  context.killSession(s); context.askKill(s);
  assert.equal(context.killProc.running, false);
  assert.equal(context.confirmOpen, false);
  assert.equal(context.actionError, 'razer not checked yet');
  context.hostState = { razer: 'down' };
  context.askKill(s);
  assert.equal(context.confirmOpen, false);
  context.hostState = { razer: 'ok' };
  context.killSession(s);
  assert.equal(context.killProc.running, true);
  assert.equal(context.stateOfHost('other'), 'checking');
  context.hostNames = ['razer', 'b']; context.hostState = { razer: 'ok' };
  assert.match(context.hostLines()[0].text, /… b checking/);
}
console.log('PASS: kill is refused on a checking or down host');

{
  fresh();
  let applied = 0;
  context.applyHostPayload = () => { applied++; };
  context.pollGen = 2;
  finish({ kind: 'host', gen: 1, modelData: 'razer' }, '{"ok":true}', 0);
  assert.equal(applied, 0, 'an older generation is ignored');
  finish({ kind: 'host', gen: 2, modelData: 'razer' }, '{"ok":true}', 0);
  assert.equal(applied, 1);
  let restarted = 0;
  const poll = { kind: 'host', gen: 2, modelData: 'razer', restartPending: true, start() { restarted++; } };
  finish(poll, '{"ok":true}', 0);
  assert.equal(restarted, 1);
  assert.equal(poll.restartPending, false);
  context.opened = false;
  poll.restartPending = true;
  finish(poll, '{"ok":true}', 0);
  assert.equal(restarted, 1, 'a closed menu does not restart');
}
console.log('PASS: old poll generations are ignored and restartPending restarts');

{
  fresh();
  context.hostNames = ['a', 'b']; context.hostSessions = { a: [], b: [] }; context.hostState = { a: 'ok', b: 'ok' };
  context.applyHosts(['a']);
  assert.equal(JSON.stringify(Object.keys(context.hostSessions)), '["a"]');
  assert.equal(JSON.stringify(Object.keys(context.hostState)), '["a"]');
}
console.log('PASS: applyHosts prunes what left');

// #42: why a host failed, from the poll's completion to the error line.
{
  fresh();
  context.applyHostPayload = real.applyHostPayload;
  Object.assign(context, { remote: true, opened: true, hostNames: ['a', 'b'], hostState: {}, hostError: {},
                           hostSessions: {}, hostsFileError: '', actionError: '', errorText: '', appError: '',
                           reachable: true, hiddenSessions: 0, pollGen: 3 });
  const bad = () => context.hostLines().filter((l) => l.bad).map((l) => l.text).join('; ');
  const poll = (host, out, code = 0, gen = 3) => finish({ kind: 'host', gen, modelData: host }, out, code);
  poll('a', '{"ok":false,"error":"a: ssh login refused","sessions":[]}');
  poll('b', '{"ok":false,"error":"b timed out","sessions":[]}');
  assert.equal(context.hostState.a, 'down');
  assert.equal(bad(), '✕ a: ssh login refused; ✕ b timed out', 'two failed hosts are both named');
  poll('a', '{"ok":true,"sessions":[{"name":"s","running":true,"agentList":[]}]}');
  assert.equal(context.hostState.a, 'ok');
  assert.equal(bad(), '✕ b timed out', 'a good answer clears the reason');
  poll('b', '{"ok":true,"missing":true,"sessions":[]}');
  assert.equal(context.hostState.b, 'empty', 'no herdr is an answer');
  assert.equal(context.hostLines()[0].text, '● a running   ○ b herdr is not installed');
  assert.equal(bad(), '', 'no herdr there is not a failure');
  poll('b', '{"ok":true,"sessions":[]}');
  assert.equal(bad(), '');
  poll('b', '{"ok":false,"error":"b timed out"}', 0, 2);
  assert.equal(bad(), '', 'an older poll says nothing');
  poll('b', '{"ok":true,"sessions":[]}', 1);
  assert.equal(context.hostState.b, 'down', 'a non-zero exit is a failure');
  assert.equal(bad(), '✕ b: herdr-sessions exited with code 1');
  poll('b', '{"ok":false,"error":"b: name not found"}', 1);
  assert.equal(bad(), '✕ b: name not found', 'its own reason is kept');
  poll('b', '{"ok":false,"error":"busy box"}');
  assert.equal(bad(), '✕ b: busy box', 'sharing a first letter is not naming the host');
  poll('b', 'garbage');
  assert.equal(bad(), '✕ unexpected output from b');
  poll('b', '{"ok":true,"sessions":{}}');
  assert.equal(context.hostState.b, 'down', 'sessions must be a list');
  context.applyHosts(['a']);
  assert.equal(bad(), '', 'a removed host takes its reason along');
  assert.equal(context.errorLine(), '', 'the error line leaves hosts to their own lines');
  context.opened = false;
  poll('a', '{"ok":false,"error":"a timed out"}');
  assert.equal(bad(), '', 'a closed menu takes no reasons');
}
console.log('PASS: a failed host says why, and stops saying it');

// #43: many failures stay within six lines, and are all read out.
{
  fresh();
  const names = Array.from({ length: 12 }, (x, i) => 'h' + i);
  Object.assign(context, { remote: true, hostNames: names, hostState: {}, hostError: {} });
  names.forEach((n, i) => { context.hostState[n] = i < 2 ? 'ok' : 'down'; if (i > 1) context.hostError[n] = n + ' timed out'; });
  const lines = context.hostLines();
  assert.equal(lines.length, 5, 'one shared line, three failures, one for the rest');
  assert.equal(lines[4].text, 'and 7 more hosts did not answer');
  assert.ok(lines[4].bad);
  for (const n of names) assert.match(context.hostsSpoken(), new RegExp(n + '\\b'));
  context.remote = false;
  assert.equal(context.hostLines().length, 0, 'the bar panel has no host lines');
}
// #43: the empty text, by surface and by what has answered.
{
  const NONE = 'No herdr sessions.', PRESS = 'No herdr sessions. Press n to start one.';
  const look = (o, menu, panel) => {
    fresh();
    Object.assign(context, { listed: true, appListed: true, herdrMissing: false, hcAvailable: true, appError: '',
                             reachable: true, hostNames: [], hostState: {}, hostError: {} }, o);
    context.remote = true; assert.equal(context.emptyText(), menu, 'menu ' + JSON.stringify(o));
    context.remote = false; assert.equal(context.emptyText(), panel, 'panel ' + JSON.stringify(o));
  };
  const hosts = (a, b) => ({ hostNames: ['a', 'b'], hostState: { ...(a && { a }), ...(b && { b }) } });
  look({}, PRESS, NONE);
  look({ reachable: false }, '', '');
  look({ listed: false }, 'Looking for sessions…', 'Looking for sessions…');
  look({ herdrMissing: true, appListed: false }, 'Looking for sessions…', 'Looking for sessions…');
  look({ herdrMissing: true, appListed: false, hcAvailable: false }, 'herdr is not installed on this machine.', 'herdr is not installed on this machine.');
  look({ herdrMissing: true }, 'No agents in the desktop app.', 'No agents in the desktop app.');
  look({ herdrMissing: true, appError: 'x' }, '', '');
  look(hosts('ok'), 'Waiting for b…', NONE);
  look(hosts(), 'Waiting for a, b…', NONE);
  look({ hostNames: Array.from({ length: 30 }, (_, i) => 'h' + i) }, 'Waiting for h0, h1, h2 and 27 more…', NONE);
  look(hosts('empty', 'down'), 'No sessions found. Some hosts did not answer.', NONE);
  look(hosts('empty', 'empty'), PRESS, NONE);
  look({ ...hosts('empty', 'empty'), herdrMissing: true, hcAvailable: false },
       'No sessions on your hosts. herdr is not installed here.', 'herdr is not installed on this machine.');
  // What sets those states: every local answer, good or bad.
  fresh();
  Object.assign(context, { listed: false, appListed: false, herdrMissing: false });
  context.applyPayload('{"ok":true,"missing":true,"sessions":[]}', 0);
  assert.equal(context.listed && context.herdrMissing, true);
  context.applyPayload('{"ok":true,"sessions":[]}', 0);
  assert.equal(context.herdrMissing, false, 'demo mode, or an install, clears it');
  context.listed = false; context.applyPayload('garbage', 0);
  assert.equal(context.listed, true, 'a failed answer is an answer');
  assert.equal(context.emptyText(), '');
  Object.assign(context, { reachable: true, hcAvailable: true, appError: '' });
}
console.log('PASS: host lines stay short, and an empty card says which case it is');

// #41: a host's row that claims to be a desktop-app row, given to the store as
// the script would never pass it on.
{
  const forged = { kind: 'app', name: 'evil', host: '', spaceId: 'sp1', running: true,
                   agentList: [{ pane: 't1', kind: 'permission', status: 'working', cascadeKey: '' }] };
  // JSON's __proto__ is an own key there, and a prototype once it is copied.
  const inherited = JSON.stringify({ ok: true, sessions: [forged] }).replace('"kind":"app"', '"__proto__":{"kind":"app"}');
  const setup = (text = JSON.stringify({ ok: true, sessions: [forged] })) => {
    fresh();
    context.applyHostPayload = real.applyHostPayload;
    Object.assign(context, { hostNames: ['razer'], hostError: {}, appSessions: [], appHostSessions: [], appStale: false,
                             appMachines: [{ name: 'razer', state: 'connected' }] });
    context.applyHostPayload('razer', text, 0);
    context.rebuild();
    context.cursor = context.navRows.findIndex((r) => r.agentIndex === 0);
    assert.ok(context.cursor >= 0, 'the agent has a row');
  };
  for (const text of [undefined, inherited]) {
    setup(text);
    const row = context.hostSessions.razer[0];
    assert.equal(row.kind, '', 'the store drops kind');
    assert.equal(row.host, 'razer', 'and keeps the host it asked');
    assert.equal(row.agentList[0].kind, 'permission', "an agent's own kind stays");
    context.requestInterrupt();
    assert.equal(context.actionProc.running, false, 'i starts nothing');
    context.askKill(context.sessionAt(context.cursor));
    assert.equal(context.confirmAction, 'kill', 'K asks about the session');
    context.confirmPending();
    assert.deepEqual(Array.from(context.killProc.command), ['herdr-sessions', '--host', 'razer', 'kill', 'evil']);
    context.activateCursor();
    assert.deepEqual(Array.from(context.actionProc.command), ['herdr-sessions', '--host', 'razer', 'open', 'evil']);
  }
  // A real app row, from this machine's own app-list, still takes the app path.
  setup();
  Object.assign(context, { hostSessions: {}, appHostSessions: [{ ...forged, host: 'razer', agentList: [{ pane: 'razer/t1', status: 'working' }] }] });
  context.rebuild();
  context.cursor = context.navRows.findIndex((r) => r.agentIndex === 0);
  context.requestInterrupt();
  assert.deepEqual(Array.from(context.actionProc.command), ['herdr-sessions', 'app-interrupt', 'razer/t1']);
}
console.log('PASS: a remote host cannot make a key act on a desktop-app agent');

// #43: two rows alike from a host. The first is the only one there is, so a
// confirmation can never land on the other.
{
  fresh();
  context.applyHostPayload = real.applyHostPayload;
  Object.assign(context, { hostNames: ['razer'], hostError: {}, appSessions: [], appHostSessions: [] });
  const twin = (running, title) => ({ name: 'twin', running, agentList: [{ pane: 'w1:p1', title, status: 'idle' }] });
  const poll = (...rows) => { context.applyHostPayload('razer', JSON.stringify({ ok: true, sessions: rows }), 0); context.rebuild(); };
  poll(twin(true, 'first'), twin(false, 'second'));
  assert.deepEqual(context.sessions.map((x) => x.agentList[0].title), ['first'], 'one row per key');
  context.askKill(context.sessions[0]);
  assert.equal(context.confirmAction, 'kill');
  poll(twin(false, 'second'));
  context.confirmPending();
  assert.equal(context.killProc.running, false, 'the row that was asked about is gone: nothing runs');
  assert.match(context.actionError, /changed; nothing done/);
}
console.log('PASS: two rows with one key are one row');

for (const [pane, good] of [['-h:1', false], ['--help:1', false], ['-x:p1', false], ['w1:p2', true], ['_a:1', true]])
  assert.equal(context.validPane(pane), good, `validPane ${pane}`);
{
  fresh();
  context.focusAgent({ name: 'a', host: '', running: true }, { pane: '-h:1' });
  assert.deepEqual(Array.from(context.actionProc.command), ['herdr-sessions', 'open', 'a'], 'a refused pane opens its session');
}
console.log('PASS: a pane id cannot start like an option');

// #41: the orders Quickshell gives, and an exit that comes first. "stopped" is
// the runningChanged that calls startFailed.
for (const kind of ['list', 'applist', 'host']) {
  for (const order of [['out', 'exit', 'stopped'], ['exit', 'out', 'stopped'], ['exit', 'stopped', 'out'], ['stopped', 'stopped']]) {
    fresh();
    const got = [];
    context.complete = (k, out, code) => got.push([k, out, code]);
    const proc = { kind, open: true };
    for (const signal of order) {
      if (signal === 'stopped') context.startFailed(proc);
      else context.storeResult(proc, signal, signal === 'out' ? '{"ok":true}' : 0);
    }
    assert.equal(got.length, 1, `${kind} completes once, order ${order}`);
    if (order.includes('exit')) assert.deepEqual(got[0], [kind, '{"ok":true}', 0], `${kind} is a good result, order ${order}`);
    else assert.match(got[0][1], /could not start/, `${kind} never started`);
  }
}
console.log('PASS: a poll that exits before its output is not a failed start');

// #41: a kill reply that says the agents changed, by the state of the surface.
{
  const opening = modelSource.match(/  onOpenedChanged: \{\n([^]*?)\n  \}/);
  assert.ok(opening, 'Missing onOpenedChanged');
  const notice = modelSource.match(/readonly property string changedNotice: "([^"]+)"/);
  assert.equal(notice && notice[1], 'the agents to end changed; press the key again');
  const row = { kind: 'app', name: 's', host: '', spaceId: 'sp1', running: true, agentList: [{ pane: 't1', cascadeKey: '' }] };
  const reply = '{"ok":false,"changed":true,"cascade":[{"address":"t2","title":"x"}],"cascadeKey":"t2"}';
  let cards = 0, settled = 0;
  const kept = { settle: context.settle, appRunList: context.appRunList };
  const setup = (remote, opened) => {
    fresh();
    cards = settled = 0;
    Object.assign(context, { remote, opened, changedNotice: notice[1], pendingNotice: '',
                             setOpened() {}, activeCard: { beginConfirm() { cards++; }, endConfirm() {} },
                             settle() { settled++; }, appRunList() {} });
    context.appKill(row, row.agentList[0]);
    assert.equal(context.killProc.running, true);
  };
  const open = (state) => { context.opened = state; vm.runInContext(`(() => {${opening[1]}\n})()`, context); };
  for (const remote of [true, false]) {
    const where = remote ? 'menu' : 'panel';
    setup(remote, true);
    open(false);
    finish(context.killProc, reply, 0);
    assert.equal(context.confirmOpen, false, `${where}: no dialog while closed`);
    assert.equal(context.confirmTarget, null);
    assert.equal(cards, 0, `${where}: no card takes the focus`);
    assert.equal(settled, 1, `${where}: the list is read again`);
    open(true);
    assert.equal(context.actionError, notice[1], `${where}: opening says why`);
    open(false); open(true);
    assert.equal(context.actionError, '', `${where}: once`);
    // Open, which a pinned panel is as well: the dialog comes back.
    setup(remote, true);
    finish(context.killProc, reply, 0);
    assert.equal(context.confirmOpen, true, `${where}: the dialog opens while open`);
    assert.equal(context.confirmAgent.cascadeKey, 't2');
    assert.equal(cards, 1);
    assert.equal(context.pendingNotice, '');
  }
  // An action that fails while closed is kept beside the notice, either way round.
  for (const remote of [true, false]) {
    for (const killFirst of [true, false]) {
      setup(remote, false);
      context.run('open', { name: 'a', host: '', running: true });
      if (killFirst) finish(context.killProc, reply, 0);
      finish(context.actionProc, '{"ok":false,"error":"boom"}', 0);
      if (!killFirst) finish(context.killProc, reply, 0);
      assert.deepEqual(context.finished, [['open', false]], 'the menu still hears that it ended');
      open(true);
      assert.deepEqual(context.actionError.split('; ').sort(), ['boom', ...notice[1].split('; ')].sort());
      open(false); open(true);
      assert.equal(context.actionError, '');
    }
  }
  // A key too long for one argument never becomes a command.
  setup(true, true);
  context.killProc = { running: false };
  context.appKill(row, { pane: 't1', cascadeKey: 't'.repeat(65537) });
  assert.equal(context.killProc.running, false);
  assert.equal(context.actionError, 'too many agents to end at once');
  Object.assign(context, kept, { activeCard: null });
}
console.log('PASS: a changed kill opens no dialog on a closed surface, and the next opening says so');

// #42: the hosts file, through what the FileView calls.
{
  fresh();
  let reloads = 0;
  context.Qt = { callLater: (f) => f() };
  context.hostsFile = { reload() { reloads++; } };
  Object.assign(context, { remote: true, opened: true, hostNames: [], hostError: {}, hostState: {}, hostSessions: {},
                           hostsMissing: false, hostsReading: true, hostsReadAgain: false, actionError: '',
                           errorText: '', appError: '', reachable: true, hiddenSessions: 0 });
  context.hostsLoaded('{"hosts":["good","bad host","-x"]}');
  assert.deepEqual(Array.from(context.hostNames), ['good'], 'the good host still works');
  assert.equal(context.errorLine(), 'herdr.json: 2 host names not accepted');
  context.hostsLoaded('{"hosts":["good"]}');
  assert.equal(context.errorLine(), '', 'a corrected file clears the message');
  context.hostsLoaded(null);
  assert.equal(context.hostsMissing, true);
  assert.equal(context.hostNames.length, 0);
  assert.equal(context.errorLine(), '', 'no file is not a mistake');
  context.hostsReload();
  context.hostsReload();
  assert.equal(reloads, 1, 'one read at a time');
  context.hostsLoaded(null);
  assert.equal(reloads, 2, 'a change during a failed read is read again');
  context.hostsLoaded('{"hosts":["late"]}');
  assert.equal(reloads, 2);
  assert.equal(context.hostsMissing, false);
  assert.deepEqual(Array.from(context.hostNames), ['late']);
}
console.log('PASS: herdr.json mistakes are named, and a late file is read');

{
  fresh();
  context.localSessions = [{ name: 'a', running: true, readable: false, agentList: [] }];
  context.rebuild();
  assert.equal(context.unreadableCount, 1);
  assert.equal(context.countLabel(context.sessions[0]), 'unreadable');
  assert.match(context.tooltipText(), /1 unreadable/);
  assert.equal(context.countLabel({ running: true, agents: 3, hiddenAgents: 2 }), '3 agents (2 not shown)');
  context.reachable = false; context.errorText = 'boom';
  assert.equal(context.tooltipText(), 'Herdr: boom, 1 herdr server, 1 unreadable', 'the classic error stands next to the counts');
}
console.log('PASS: the tooltip shows unreachable and unreadable');

assert.equal(context.cleanTitle('⠋ build'), 'build');
assert.equal(context.cleanTitle('✳ ● working'), 'working');
assert.equal(context.cleanTitle('日本語 task'), '日本語 task');
assert.equal(context.cleanTitle('✳'), '✳');
console.log('PASS: cleanTitle strips spinners, keeps CJK');

{
  fresh();
  const mk = (seq1, seq2) => [
    { name: 'a', agentList: [{ pane: 'w1:p1', status: 'blocked', seq: seq1 }] },
    { name: 'b', agentList: [{ pane: 'w1:p1', status: 'blocked', seq: seq2 }] }];
  context.updateAttention(mk(5, 5));
  assert.equal(context.root.attentionKey, '', 'equal seq: nobody blinks');
  context.root.wantingBefore = {};
  context.updateAttention(mk(5, 7));
  assert.match(context.root.attentionKey, /b/);
}
console.log('PASS: an equal-seq tie blinks nobody');

{
  fresh();
  context.opened = false;
  // The store's own demand counts (#30 P2), not a surface's display counts.
  context.demandBlocked = 0;
  context.demandWorking = 0;
  context.doneCount = 3;
  assert.equal(context.pollInterval(), 20000);
  context.demandWorking = 1;
  assert.equal(context.pollInterval(), 5000);
  context.opened = true;
  assert.equal(context.pollInterval(), 3000);
}
console.log('PASS: a done-only list polls every 20 s');


// herdr-core and herdr-app: the subscription, the sources, the keys, the
// kind-aware actions and the "not live" refusals.
{
  const timer = () => ({ running: false, starts: 0, restarts: 0, interval: 0,
    start() { this.running = true; this.starts++; },
    restart() { this.running = true; this.restarts++; },
    stop() { this.running = false; } });
  const appFresh = () => {
    fresh();
    Object.assign(context, {
      hcAvailable: true, appStale: false, appDirty: false, appSubLive: false, appError: '',
      appSessions: [], appHostSessions: [], appMachines: [], appErrors: [], appErrorCount: 0,
      appBackoffMs: 2000, appBackoffCur: 0,
      appGen: 0, appListRetries: 0, appCoalesce: timer(), appWatchdog: timer(), appBackoff: timer(), appRetry: timer(),
      appSubProc: { running: false, launched: false, exited: false },
      appListProc: { running: false, open: false, kind: 'applist' },
      confirmAgent: null,
      beginConfirms: 0, emitted: 0, prompts: 0,
      activeCard: { beginConfirm() { context.beginConfirms++; }, endConfirm() {} },
      newSessionRequested() { context.emitted++; }, promptRequested() { context.prompts++; },
    });
    Object.assign(context.root, { urgent: 'URGENT' });
    context.urgent = 'URGENT';
  };
  const listOut = (rows, machines = [], extra = {}) => JSON.stringify({ ok: true, error: '', sessions: rows, machines, ...extra });
  const app = (spaceId, host, ...addrs) => ({ kind: 'app', name: 'space ' + spaceId, host, spaceId, running: true,
    readable: true, agents: addrs.length, projects: [],
    agentList: addrs.map((a) => ({ title: 't' + a, status: 'idle', kind: null, pane: a, tab: '',
      seq: 0, cascade: [], cascadeKey: '' })) });
  const runList = (rows, machines) => {
    context.appListProc.running = false;
    context.appListProc.gen = context.appGen;
    // Tagged as appRunList() tags it: --remote exactly while a remote view is open.
    context.appListProc.remote = context.anyRemoteOpen;
    context.appListProc.remoteGen = context.remoteGen;
    finish(context.appListProc, listOut(rows, machines), 0);
  };

  // Coalescing, heartbeats, the dirty rerun
  appFresh();
  context.appStart();
  assert.equal(context.appSubProc.running, true);
  context.appLine('{"seq":1,"terminals":[]}');
  for (let i = 0; i < 3; i++) context.appLine('{"event":"x"}');
  assert.equal(context.appCoalesce.starts, 1, 'a burst starts the timer once');
  context.appCoalesce.running = false;
  context.appRunList();
  assert.deepEqual(Array.from(context.appListProc.command), ['herdr-sessions', 'app-list', '--remote']);
  context.appLine('{"event":"y"}');
  assert.equal(context.appDirty, true);
  assert.equal(context.appCoalesce.starts, 1, 'a line during a run does not start the timer');
  context.appListProc.command = null;
  runList([]);
  assert.ok(context.appListProc.command, 'dirty gives exactly one more run');
  assert.equal(context.appDirty, false);
  context.appListProc.command = null;
  runList([]);
  assert.equal(context.appListProc.command, null, 'and no more than one');
  const before = context.appCoalesce.starts, wd = context.appWatchdog.restarts;
  context.appLine('{"type":"heartbeat"}');
  context.appLine('not json');
  assert.equal(context.appCoalesce.starts, before, 'heartbeats and junk trigger nothing');
  assert.equal(context.appWatchdog.restarts, wd + 2, 'but every line resets the watchdog');
  console.log('PASS: a burst coalesces to one app-list, dirty reruns once, heartbeats only reset the watchdog');

  // Staleness and backoff
  appFresh();
  context.appStart();
  context.appLine('{"seq":1,"terminals":[]}');
  context.appSubDown();
  assert.equal(context.appStale, true);
  assert.equal(context.appSubProc.running, false, 'a silent subscription is killed');
  assert.equal(context.appBackoff.interval, 2000);
  context.appSubDown();
  assert.equal(context.appBackoff.starts, 1, 'a second down while waiting does nothing');
  context.appSubExited();
  assert.equal(context.appBackoff.starts, 1, 'the exit of a process we killed is ignored');
  context.appBackoff.running = false;
  context.appStart();
  assert.equal(context.appSubProc.running, true);
  context.appSubExited();                          // it died by itself
  assert.equal(context.appBackoff.interval, 4000, 'backoff doubles');
  assert.equal(context.appStale, true);
  context.appBackoff.running = false;
  context.appStart();
  runList([]);                                     // answered before any line arrived
  assert.equal(context.appStale, true, 'a list that lands while the subscription is down does not clear stale');
  context.appLine('{"seq":2,"terminals":[]}');
  runList([]);
  assert.equal(context.appStale, false);
  assert.equal(context.appBackoffCur, 0, 'backoff resets after a good list');
  context.appListProc.running = false;
  finish(context.appListProc, '{"ok":false,"error":"boom"}', 1);
  assert.equal(context.appStale, true);
  assert.equal(context.appError, 'boom');
  assert.equal(context.actionError, '', 'a list failure never touches actionError');
  console.log('PASS: stale until a good app-list, backoff doubles and resets');

  // No hc at all
  appFresh();
  context.appSessions = [app('sp1', '', 't1')];
  context.appSubProc.launched = true;
  context.appSubStartFailed();
  assert.equal(context.hcAvailable, false);
  assert.equal(context.appSessions.length, 0);
  context.appStart();
  context.appSubDown();
  assert.equal(context.appSubProc.running, false, 'no retry');
  assert.equal(context.appBackoff.starts, 0);
  console.log('PASS: no hc means no rows and no retry');

  // Four sources, the menu split, keys, the cursor
  appFresh();
  context.hostNames = ['razer'];
  context.localSessions = [{ name: 'c1', running: true, agentList: [{ pane: 'w1:p1', status: 'idle' }] }];
  context.hostSessions = { razer: [{ name: 'c2', host: 'razer', running: true, agentList: [] }] };
  context.hostState = { razer: 'ok' };
  runList([app('sp1', '', 't1'), app('sp1', 'razer', 'razer/t1'), app('sp2', '', 't2')],
          [{ name: 'razer', state: 'connected' }]);
  assert.deepEqual(Array.from(context.sessions, (x) => x.name),
    ['c1', 'space sp1', 'space sp2', 'c2', 'space sp1']);
  assert.equal(context.sessions[1].host, '');
  assert.equal(context.sessions[4].host, 'razer');
  const keys = new Set(Array.from(context.sessions, (x) => context.sessionKey(x)));
  assert.equal(keys.size, 5, 'no key collides');
  assert.notEqual(context.sessionKey({ kind: 'app', host: '', spaceId: 'sp1' }),
                  context.sessionKey({ name: 'sp1' }));
  context.cursorPlaced = true; context.cursor = 1;   // sp1's agent; classic c1 is row 0
  assert.equal(context.agentAt(context.cursor).pane, 't1');
  const renamed = app('sp1', '', 't1'); renamed.name = 'renamed';
  runList([app('sp0', '', 't0'), renamed, app('sp2', '', 't2'), app('sp1', 'razer', 'razer/t1')],
          [{ name: 'razer', state: 'connected' }]);
  assert.equal(context.agentAt(context.cursor).pane, 't1', 'the cursor follows a renamed space');
  // the bar's instance never gets remote rows
  context.remote = false;
  runList([app('sp1', '', 't1'), app('sp1', 'razer', 'razer/t1')]);
  assert.equal(context.appHostSessions.length, 0);
  assert.equal(context.sessions.filter((x) => x.kind === 'app').length, 1);
  console.log('PASS: the four sources merge, the bar gets no remote rows, keys differ, the cursor follows');

  // App config errors (#34): set by a good list, kept by a failed or stale
  // one, cleared by a good list without them and when hc is absent.
  appFresh();
  const listWith = (extra, code = 0, gen = context.appGen) => {
    context.appListProc.running = false;
    context.appListProc.gen = gen;
    finish(context.appListProc, extra === null ? 'not json' : listOut([], [], extra), code);
  };
  listWith({ appErrors: ['keys.json: bad', 5], appErrorCount: 2 });
  assert.deepEqual(Array.from(context.appErrors), ['keys.json: bad'], 'only strings are kept');
  assert.equal(context.appErrorCount, 2);
  assert.equal(context.appConfigLine(), 'Herdr app config: keys.json: bad (+1 more)');
  listWith(null, 1);
  assert.equal(context.appErrorCount, 2, 'a failed list keeps the errors');
  listWith({ appErrors: [], appErrorCount: 0 }, 0, context.appGen + 1);
  assert.equal(context.appErrorCount, 2, 'a stale answer changes nothing');
  listWith({});
  assert.equal(context.appErrorCount, 0, 'a good list without errors clears them');
  assert.deepEqual(Array.from(context.appErrors), []);
  listWith({ appErrors: ['x'], appErrorCount: 'many' });
  assert.equal(context.appErrorCount, 1, 'a non-numeric count falls back to the lines');
  context.appSubStartFailed();
  assert.equal(context.appErrorCount, 0, 'no hc clears them');
  assert.deepEqual(Array.from(context.appErrors), []);

  // An open surface asks the app list on the poll; a closed one does not, and
  // a running list is never queued behind.
  appFresh();
  Object.assign(context, { remote: false, listProc: { running: true, open: true } });
  context.opened = true;
  context.appListProc.command = null;
  context.refresh();
  assert.deepEqual(Array.from(context.appListProc.command), ['herdr-sessions', 'app-list']);
  context.appListProc.command = null;
  context.refresh();
  assert.equal(context.appListProc.command, null, 'a running list is not asked again');
  assert.equal(context.appDirty, false, 'nor queued');
  Object.assign(context.appListProc, { running: false, open: false });
  context.opened = false;
  context.refresh();
  assert.equal(context.appListProc.command, null, 'a closed surface waits for hc events');
  context.hcAvailable = false;
  context.opened = true;
  context.refresh();
  assert.equal(context.appListProc.command, null, 'no hc, no app list');
  context.remote = true;
  console.log('PASS: app config errors follow the list; an open surface polls the app list');

  // Enter on a sub-agent's row focuses the sub-agent, not its parent (#34, D1).
  appFresh();
  context.hostNames = [];
  context.sessions = [];
  const team = app('sp1', '', 't2', 't9');
  team.agentList[1].title = 'helper';
  runList([team]);
  let subRow = -1;
  for (let i = 0; i < 6; i++) if (context.agentAt(i) && context.agentAt(i).pane === 't9') { subRow = i; break; }
  assert.ok(subRow >= 0, 'the sub-agent has a row');
  context.cursor = subRow; context.cursorPlaced = true;
  context.actionProc = { running: false, kind: 'action' };
  context.activateCursor();
  assert.deepEqual(Array.from(context.actionProc.command), ['herdr-sessions', 'app-focus', 't9']);
  console.log('PASS: Enter on a sub-agent focuses the sub-agent');

  // Dispatch by kind
  appFresh();
  context.hostNames = [];
  runList([app('sp1', 'razer', 'razer/t3')], [{ name: 'razer', state: 'connected' }]);
  const row = context.sessions[0];
  const last = () => Array.from(context.actionProc.command);
  context.openSession(row);
  assert.deepEqual(last(), ['herdr-sessions', 'app-focus', 'razer/t3']);
  assert.equal(context.actionDismiss, true);
  assert.equal(context.run('kill', row), false, 'a classic action never targets an app row');
  context.killSession(row);
  assert.equal(context.killProc.running, false);
  context.actionProc = { running: false, kind: 'action' };
  context.cursor = 0;
  context.requestInterrupt();
  assert.deepEqual(last(), ['herdr-sessions', 'app-interrupt', 'razer/t3']);
  finish(context.actionProc, '{"ok":true,"note":"still working"}', 0);
  assert.equal(context.actionError, 'still working');
  assert.equal(context.newAppSpace('razer', 'proj', ''), true);
  assert.deepEqual(last(), ['herdr-sessions', 'app-new', 'proj', '', 'razer']);
  finish(context.actionProc, '{"ok":true}', 0);
  context.newAppSpace('', 'proj', '/home/x');
  assert.deepEqual(last(), ['herdr-sessions', 'app-new', 'proj', '/home/x', '']);
  finish(context.actionProc, '{"ok":true}', 0);
  assert.equal(context.newAppSpace('', 'bad name', ''), false);
  context.askDelete(row);
  assert.equal(context.confirmOpen, false);
  console.log('PASS: app rows dispatch to the app subcommands with the right arguments');

  // Kill: confirm names the cascade; a changed reply reopens it
  appFresh();
  const withCascade = app('sp1', '', 't3');
  Object.assign(withCascade.agentList[0], { title: 'lead', cascadeKey: 't4',
    cascade: [{ address: 't4', title: 'sub-agent' }] });
  runList([withCascade]);
  context.cursor = 0; context.cursorPlaced = true;
  context.askKill(context.sessions[0]);
  assert.equal(context.confirmOpen, true);
  assert.equal(context.killProc.running, false, 'asks first');
  assert.match(context.confirmMessage(), /lead/);
  assert.match(context.confirmMessage(), /t4 sub-agent/);
  context.confirmPending();
  assert.deepEqual(Array.from(context.killProc.command), ['herdr-sessions', 'app-kill', 't3', 't4']);
  context.killProc.running = false;
  finish(context.killProc, JSON.stringify({ ok: false, changed: true,
    cascade: [{ address: 't4', title: 'sub-agent' }, { address: 't9', title: 'late child' }],
    cascadeKey: 't4,t9' }), 0);
  assert.equal(context.confirmOpen, true, 'a changed reply reopens the confirmation');
  assert.equal(context.beginConfirms, 2);
  assert.match(context.confirmMessage(), /t9 late child/);
  assert.equal(context.actionError, '');
  context.confirmPending();
  assert.deepEqual(Array.from(context.killProc.command), ['herdr-sessions', 'app-kill', 't3', 't4,t9']);
  console.log('PASS: kill confirms with the cascade and reopens when it changed');

  // Not live
  const refusals = [
    ['stale', () => { context.appStale = true; }, 'desktop app', 'sp1', ''],
    ['machine', () => { context.appMachines = [{ name: 'razer', state: 'disconnected' }]; }, 'razer', 'sp2', 'razer'],
  ];
  for (const [, make, who, space, host] of refusals) {
    appFresh();
    runList([app(space, host, host ? 'razer/t1' : 't1')], [{ name: 'razer', state: 'connected' }]);
    make();
    const target = context.sessions[0];
    context.cursor = 0; context.cursorPlaced = true;
    const attempts = [
      () => context.focusAgent(target, target.agentList[0]),
      () => context.openSession(target),
      () => context.requestInterrupt(),
      () => context.askKill(target),
      () => context.requestNew(),
      () => context.requestPrompt(),
      () => context.newAppSpace(host, 'p', ''),
    ];
    for (const attempt of attempts) {
      context.actionError = '';
      attempt();
      assert.equal(context.actionError, who + ' is not live');
    }
    assert.equal(context.actionProc.running, false);
    assert.equal(context.confirmOpen, false);
    assert.equal(context.emitted + context.prompts, 0);
    assert.equal(context.subtitleFor(target), 'not live');
  }
  console.log('PASS: a not-live row refuses focus, prompt, interrupt, kill and new');

  // Review fixes
  // A refused kill must not retarget the kill that is running.
  appFresh();
  runList([app('sp1', '', 't1', 't2')]);
  const [kA, kB] = context.sessions[0].agentList;
  context.appKill(context.sessions[0], kA);
  assert.equal(context.killProc.running, true);
  const runningMeta = context.killProc.meta;
  context.appKill(context.sessions[0], kB);
  assert.equal(context.killProc.meta, runningMeta, 'a refused start leaves the running slot meta untouched');
  assert.equal(context.killAgentRef, kA, 'the running kill keeps its target');
  assert.match(context.actionError, /busy/);
  console.log('PASS: an overlapping kill does not overwrite the running target');

  // An app-list that began before a start failure or restart is dropped.
  appFresh();
  context.appStart();
  context.appRunList();
  const staleRun = context.appListProc.gen;
  context.appSubProc.launched = true;
  context.appSubStartFailed();
  context.appListProc.running = false;
  finish(context.appListProc, listOut([app('sp1', '', 't1')]), 0);
  assert.equal(staleRun !== context.appGen, true);
  assert.equal(context.appSessions.length, 0, 'a late list cannot repopulate rows after hc failed');
  assert.equal(context.appRowStale(app('sp1', '', 't1')), true, 'no hc: every app row is not live');
  appFresh();
  context.appStart();
  context.appRunList();
  context.appSubDown(); context.appBackoff.running = false; context.appStart();
  context.appListProc.running = false;
  finish(context.appListProc, listOut([app('sp1', '', 't1')]), 0);
  assert.equal(context.appSessions.length, 0, 'a list from before a restart is dropped');
  console.log('PASS: a stale-generation app-list is ignored, and no hc means not live');

  // A failed app-list is retried through the backoff.
  appFresh();
  context.appStart();
  context.appLine('{"seq":1,"terminals":[]}');
  context.appRunList();
  context.appListProc.running = false;
  finish(context.appListProc, '{"ok":false,"error":"boom"}', 0);
  assert.equal(context.appRetry.starts, 1);
  assert.equal(context.appRetry.interval, 2000);
  context.appRunList();
  context.appListProc.running = false;
  finish(context.appListProc, '{"ok":false,"error":"boom"}', 0);
  assert.equal(context.appRetry.starts, 1, 'one retry at a time');
  context.appRetry.running = false;
  context.appRunList();
  context.appListProc.running = false;
  finish(context.appListProc, '{"ok":false,"error":"boom"}', 0);
  assert.equal(context.appRetry.interval, 4000, 'the existing backoff doubles');
  context.appRetry.running = false;
  context.appRunList();
  context.appListProc.running = false;
  finish(context.appListProc, '{"ok":false,"error":"boom"}', 0);
  assert.equal(context.appRetry.starts, 2, 'two retries, then it stops');
  context.appLine('{"event":"heartbeat"}');
  assert.equal(context.appListRetries, 2, 'a heartbeat does not reset the bound');
  context.appLine('{"event":"changed"}');
  assert.equal(context.appListRetries, 0, 'a real event resets the bound');
  console.log('PASS: a failed app-list schedules a bounded retry with backoff');

  // App spaces are not herdr servers.
  appFresh();
  context.hostNames = [];
  context.localSessions = [{ name: 'c1', running: true, agentList: [] }];
  runList([app('sp1', '', 't1'), app('sp2', '', 't2')]);
  assert.equal(context.runningCount, 1);
  assert.equal(context.agentCount, 2);
  console.log('PASS: app spaces do not count as servers');

  // updateAttention: app seqs are epoch ms, classic ones counters.
  appFresh();
  const want = (seq, kind, pane) => ({ kind, name: 'x' + pane, host: '', spaceId: 's', running: true,
    agentList: [{ pane, status: 'blocked', seq }] });
  const attn = (...rows) => {
    context.root.wantingBefore = {}; context.wantingBefore = {};
    context.root.attentionKey = ''; context.attentionKey = '';
    context.updateAttention(rows);
    return context.root.attentionKey;
  };
  assert.equal(attn(want(5, undefined, 'w1:p1'), want(1.7e12, 'app', 't1')), context.agentKey(want(5, undefined, 'w1:p1'), 'w1:p1'),
    'classic beats app on a cross-scale tie-break');
  assert.equal(attn(want(1.7e12, 'app', 't1'), want(1.7e12 + 5, 'app', 't2')),
    context.agentKey(want(0, 'app', 't2'), 't2'), 'app agents order by status_ms');
  assert.equal(attn(want(9, 'app', 't1'), want(9, 'app', 't2')), '', 'a tie inside the app scale goes to nobody');
  console.log('PASS: attention never compares app and classic seqs; classic first, apps by status_ms');

  // Helpers
  appFresh();
  assert.equal(context.validHcAddress('t3'), true);
  assert.equal(context.validHcAddress('razer/t4'), true);
  for (const bad of ['', 'w1:p1', 't3; x', '/t3', 'a/b/t3']) assert.equal(context.validHcAddress(bad), false);
  assert.equal(context.agentNote('error'), 'error');
  assert.equal(context.agentNote('blocked', 'question'), 'needs you: question');
  assert.equal(context.agentNote('blocked'), 'needs you');
  assert.equal(context.agentColor('error'), 'URGENT');
  assert.equal(context.subtitleFor(app('s', '', 't1')), 'desktop app');
  context.appMachines = [{ name: 'razer', state: 'connected' }];
  assert.match(context.subtitleFor(app('s', 'razer', 'razer/t1')), /desktop app.*razer/);
  context.appStale = true;
  assert.match(context.tooltipText(), /herdr-core not reachable/);
  console.log('PASS: validators, agentNote, agentColor, subtitles and the stale tooltip');
}

// Card.qml: the error line order, no destroy button on app rows, the `i` key.
{
  fresh();
  Object.assign(context, { appError: '', hiddenSessions: 0 });
  const set = (o) => Object.assign(context, { actionError: '', errorText: '', appError: '', reachable: true,
    hiddenSessions: 0 }, o);
  assert.equal(context.errorLine(), (set({}), ''));
  set({ hiddenSessions: 2 }); assert.equal(context.errorLine(), '2 sessions not shown');
  set({ hiddenSessions: 2, appError: 'app' }); assert.equal(context.errorLine(), 'app');
  set({ hiddenSessions: 2, appError: 'app', errorText: 'list' }); assert.equal(context.errorLine(), 'list');
  set({ appError: 'app', errorText: 'list', actionError: 'act' }); assert.equal(context.errorLine(), 'act');
  // Hosts come after everything about this machine, and only where they show.
  const remoteBefore = context.remote;
  context.remote = true; context.hostNames = ['a', 'b', 'c'];
  context.hostError = { b: 'b: ssh login refused', c: 'c timed out' }; context.hostsFileError = '';
  set({}); assert.equal(context.errorLine(), '');
  context.hostsFileError = 'herdr.json: 1 host name not accepted';
  set({}); assert.equal(context.errorLine(), 'herdr.json: 1 host name not accepted');
  set({ appError: 'app' }); assert.equal(context.errorLine(), 'app');
  set({ hiddenSessions: 2 });
  assert.match(context.errorLine(), /^2 sessions not shown; herdr\.json: 1 host/, 'hosts never hide the notice');
  context.remote = false;
  set({}); assert.equal(context.errorLine(), '', 'the bar says nothing about hosts');
  context.remote = remoteBefore; context.hostNames = []; context.hostError = {}; context.hostsFileError = '';
  const card = fs.readFileSync(`${__dirname}/../Card.qml`, 'utf8');
  assert.match(card, /visible: row\.modelData\.running && row\.modelData\.kind !== "app"\s+iconText: panel\.iconKill/);
  assert.match(card, /!row\.modelData\.isDefault\s+&& row\.modelData\.kind !== "app"\s+iconText: panel\.iconTrash/);
  assert.match(card, /t === "i"\) panel\.requestInterrupt\(\)/);
  assert.match(card, /text: panel\.errorLine\(\)/);
}
console.log('PASS: the error line order, no destroy button on app rows, the i key');

// #30: the shared store's demand, run with its real consumer logic in a context
// of its own (no model): processes and timers are fakes that count starts.
{
  const store = { Math, JSON, String, Array, console, script: '/s', active: false, consumers: {},
    remoteGen: 0, pollGen: 0, appGen: 0, demandBlocked: 0, demandWorking: 0, changes: 0,
    hcAvailable: true, appStale: false, appDirty: false, appSubLive: false, appError: '',
    appSessions: [], appHostSessions: [], appMachines: [], appErrors: [], appErrorCount: 0,
    appBackoffMs: 2000, appBackoffCur: 0, appListRetries: 0,
    localSessions: [], hostNames: ['razer'], hostSessions: {}, hostState: {}, reachable: true, errorText: '',
    hiddenSessions: 0, attentionKey: '', blinkExpired: false, wantingBefore: {}, attentionPrimed: false,
    hostError: {}, hostsMissing: false, hostReloads: 0,
    settingsMissing: false, settings: { notify: 'off', refresh: 'normal' }, alertFor() {} };
  store.hostsReload = () => { store.hostReloads++; };
  const timer = () => ({ running: false, starts: 0, start() { this.running = true; this.starts++; },
    restart() { this.running = true; this.starts++; }, stop() { this.running = false; } });
  const proc = (kind) => {
    const p = { kind, open: false, starts: 0, gen: 0, _running: false };
    Object.defineProperty(p, 'running', { get() { return this._running; },
      set(v) { if (v && !this._running) this.starts++; this._running = v; } });
    return p;
  };
  const host = Object.assign(proc('host'), { modelData: 'razer', restartPending: false,
    start() { this.gen = store.pollGen; this.open = true; this.running = true; } });
  const reset = () => Object.assign(store, {
    listProc: proc('list'), appListProc: proc('applist'), appSubProc: { running: false, launched: false, exited: false },
    appCoalesce: timer(), appWatchdog: timer(), appRetry: timer(), appBackoff: timer(), settleTimer: timer(),
    blinkTimer: timer(), hostPolls: { count: 1, objectAt: () => host } });
  reset();
  store.changed = () => { store.changes++; };
  store.listCompleted = () => {};
  vm.createContext(store);
  for (const name of ['consumerCount', 'setConsumer', 'attach', 'setOpened', 'remoteClosed', 'detach', 'stop',
                      'notify', 'refresh', 'storeResult', 'startFailed', 'finishRun', 'complete', 'applyAppList',
                      'appRunList', 'appStart', 'appSubDown', 'appSubExited', 'nextBackoff', 'pollInterval', 'appLine',
                      'updateAttention', 'agentWants', 'agentKey', 'sessionKey', 'applyHostPayload', 'hostReason', 'applyPayload']) {
    const m = collectorSource.match(new RegExp('  function ' + name + '\\([^)]*\\) \\{\\n[^]*?\\n  \\}'));
    assert.ok(m, `Missing store function: ${name}`);
    vm.runInContext(m[0], store);
  }
  // The demand flags are bindings: evaluate the store's own expressions.
  for (const name of ['anyAttached', 'anyOpen', 'anyRemoteOpen', 'anyRemoteAttached', 'anyLocalAttached']) {
    const m = collectorSource.match(new RegExp('readonly property bool ' + name + ': (.+)'));
    assert.ok(m, `Missing binding: ${name}`);
    Object.defineProperty(store, name, { get: () => vm.runInContext(m[1], store) });
  }
  const pollRunning = collectorSource.match(/running: (root\.active && \(root\.anyLocalAttached \|\| root\.anyOpen\))/);
  assert.ok(pollRunning, 'poll timer binding');
  store.root = store;
  const polling = () => vm.runInContext(pollRunning[1], store);
  const done = (p, out) => { p._running = false; store.storeResult(p, 'out', out); store.storeResult(p, 'exit', 0); };
  const rows = JSON.stringify({ ok: true, sessions: [
    { kind: 'app', name: 'space a', host: '', spaceId: 'a', running: true, agentList: [] },
    { kind: 'app', name: 'space b', host: 'razer', spaceId: 'b', running: true, agentList: [] }], machines: [] });

  // A bar attached closed polls; an already-open attach refreshes at once.
  store.attach('bar1', false, false);
  assert.equal(store.active, true);
  assert.equal(store.appSubProc.running, true, 'the first attach starts hc events');
  assert.equal(polling(), true, 'a bar keeps the local poll running');
  assert.equal(store.pollInterval(), 20000);
  store.attach('bar2', false, true);
  assert.equal(store.listProc.running, true, 'an open attach refreshes the list');
  assert.equal(store.appListProc.running, true, 'and the app list');
  assert.equal(store.pollInterval(), 3000, 'anyone open polls every 3 s');
  done(store.listProc, '{"ok":true,"sessions":[]}');
  done(store.appListProc, rows);
  // A bar opening while another is already open refreshes again.
  const listStarts = store.listProc.starts;
  store.setOpened('bar1', true);
  assert.equal(store.listProc.starts, listStarts + 1, 'every opening refreshes, even with another open');
  done(store.listProc, '{"ok":true,"sessions":[]}');
  done(store.appListProc, rows);
  store.setOpened('bar2', false);
  assert.equal(store.pollInterval(), 3000, 'one bar still open');
  store.setOpened('bar1', false);
  assert.equal(store.pollInterval(), 20000);
  console.log('PASS: the store polls for bars, and every opening refreshes');

  // A remote opening resets hostState and starts the host polls; --remote follows it.
  store.attach('menu', true, false);
  assert.equal(host.starts, 0, 'a closed remote surface asks no host');
  store.hostState = { razer: 'ok' };
  store.hostError = { razer: 'razer timed out' };
  assert.equal(store.hostReloads, 0);
  store.hostsMissing = true;
  store.refresh();
  assert.equal(store.hostReloads, 0, 'a bar never looks for the hosts file');
  store.setOpened('menu', true);
  assert.equal(JSON.stringify(store.hostError), '{}', 'a remote opening forgets the old reasons');
  assert.equal(store.hostReloads, 1, 'an open menu looks for a missing hosts file');
  store.hostsMissing = false;
  assert.equal(JSON.stringify(store.hostState), JSON.stringify({}), 'a remote opening resets the host states');
  assert.equal(host.starts, 1, 'and starts the host polls');
  assert.equal(JSON.stringify(store.appListProc.command), JSON.stringify(['/s', 'app-list', '--remote']));
  done(store.appListProc, rows);
  assert.equal(store.appHostSessions.length, 1, 'a remote reply while open keeps host rows');
  done(store.listProc, '{"ok":true,"sessions":[]}');
  console.log('PASS: a remote opening resets host states, starts host polls, asks --remote');

  // Closing the last remote surface stops the hosts and drops their app rows;
  // a reply asked before that brings none back.
  store.appRunList();
  assert.equal(store.appListProc.remote, true);
  const pollGen = store.pollGen, remoteGen = store.remoteGen;
  store.setOpened('menu', false);
  assert.equal(store.pollGen, pollGen + 1);
  assert.equal(store.remoteGen, remoteGen + 1);
  assert.equal(host.running, false, 'host polls stop');
  assert.equal(store.appHostSessions.length, 0, 'host app rows are dropped');
  done(store.appListProc, rows);
  assert.equal(store.appHostSessions.length, 0, 'a late remote reply keeps no host rows');
  assert.equal(store.appSessions.length, 1, 'but still updates the local app rows');
  console.log('PASS: the last remote close stops hosts; a late remote reply adds no host rows');

  // A remote opening while a local app-list is out asks again, with --remote.
  store.appRunList();
  assert.equal(JSON.stringify(store.appListProc.command), JSON.stringify(['/s', 'app-list']));
  store.setOpened('menu', true);
  assert.equal(store.appDirty, true, 'a remote open during a local app-list marks it dirty');
  done(store.appListProc, rows);
  assert.equal(JSON.stringify(store.appListProc.command), JSON.stringify(['/s', 'app-list', '--remote']), 'the rerun asks --remote');
  done(store.appListProc, rows);
  done(store.listProc, '{"ok":true,"sessions":[]}');
  host.running = false; host.open = false;
  store.setOpened('menu', false);
  console.log('PASS: a remote opening during a local app-list reruns it with --remote');

  // A quick close and reopen while a remote app-list is still out asks again.
  store.setOpened('menu', true);
  done(store.listProc, '{"ok":true,"sessions":[]}');
  host._running = false; host.open = false;
  // The opening's refresh started a remote app-list; it is still out.
  assert.equal(store.appListProc.open && store.appListProc.remote, true);
  assert.equal(store.appDirty, false);
  store.setOpened('menu', false);
  store.setOpened('menu', true);
  assert.equal(store.appDirty, true, 'an app-list from before the close is asked again');
  done(store.appListProc, rows);
  assert.equal(store.appHostSessions.length, 0, 'the old reply keeps no host rows');
  assert.deepEqual(Array.from(store.appListProc.command), ['/s', 'app-list', '--remote'], 'the rerun asks --remote');
  done(store.appListProc, rows);
  assert.equal(store.appHostSessions.length, 1, 'and its reply brings the host rows');
  done(store.listProc, '{"ok":true,"sessions":[]}');
  host._running = false; host.open = false;
  store.setOpened('menu', false);
  console.log('PASS: a quick close and reopen during a remote app-list asks again');

  // Only the menu: no periodic local poll while it is closed.
  store.detach('bar1');
  store.detach('bar2');
  assert.equal(store.active, true);
  assert.equal(polling(), false, 'only a closed menu: no local poll');
  store.setOpened('menu', true);
  assert.equal(polling(), true, 'an open menu polls');
  store.setOpened('menu', false);
  console.log('PASS: with only the menu, nothing polls while it is closed');

  // The last detach stops everything; nothing late starts anything again.
  store.setOpened('menu', true);
  const list = store.listProc, applist = store.appListProc;
  store.detach('menu');
  assert.equal(store.active, false);
  assert.equal(polling(), false);
  assert.equal(store.appSubProc.running, false, 'hc events stops');
  assert.equal(list.running, false); assert.equal(applist.running, false);
  const starts = () => store.listProc.starts + store.appListProc.starts + host.starts;
  const before = starts();
  store.appDirty = true;
  const cached = store.localSessions, appRows = store.appSessions;
  done(applist, rows);
  done(list, '{"ok":true,"sessions":[{"name":"late","running":true,"blocked":1,"agentList":[]}]}');
  store.appLine('{"event":"changed"}');
  assert.equal(store.localSessions, cached, 'a late list reply changes nothing');
  assert.equal(store.appSessions, appRows, 'nor a late app-list reply');
  assert.equal(store.appCoalesce.running || store.appWatchdog.running, false, 'a late event line arms no timer');
  assert.equal(store.blinkTimer.running, false);
  store.appSubExited();
  store.appStart();
  store.appRunList();
  store.refresh();
  assert.equal(store.appSubProc.running, false, 'no late restart of hc events');
  assert.equal(store.appBackoff.running, false, 'no backoff armed');
  assert.equal(store.listProc.running || store.appListProc.running, false, 'nothing runs');
  assert.equal(starts(), before);
  // Attaching again starts collection over.
  store.attach('bar3', false, true);
  assert.equal(store.active, true);
  assert.equal(store.appSubProc.running, true);
  assert.equal(store.listProc.running, true);
  console.log('PASS: the last detach stops everything; a late answer starts nothing; reattach restarts');
}

// #39: explain. One run per request; a late answer never lands on another agent.
{
  const runs = context.explainRunner.runs;
  const classic = (agents, host = '') => ({ name: 's1', host, running: true, agents: agents.length,
    agentList: agents.map((pane) => ({ pane, status: 'blocked', title: pane })) });
  const ok = (rule, evidence) => JSON.stringify({ ok: true, agent: 'claude', state: 'blocked', rule, evidence, note: '' });
  const out = (run, text) => context.explainStore(run, 'out', text);
  const exit = (run, code = 0) => context.explainStore(run, 'exit', code);
  context.opened = true;
  context.hideExplain(); runs.length = 0;
  context.sessions = [classic(['w1:p1', 'w1:p2'])];
  context.cursor = 0;                       // a session with agents has a row per agent only
  context.requestExplain();
  assert.equal(runs.length, 1);
  assert.deepEqual(Array.from(runs[0].command), ['herdr-sessions', 'explain', 's1', 'w1:p1']);
  assert.equal(runs[0].running, true);
  assert.equal(context.explainPending, true);
  out(runs[0], ok('perm', 'Allow?')); exit(runs[0]);
  assert.equal(context.explainText, 'blocked \u00B7 perm\nAllow?');
  assert.equal(context.explainPending, false);
  assert.equal(runs[0].destroyed, true);
  context.requestExplain();                 // same agent again: hides, runs nothing
  assert.equal(context.explainKey, '');
  assert.equal(runs.length, 1);

  // A -> B, then A answers late, in both orders: only B lands.
  for (const order of [['out', 'exit'], ['exit', 'out']]) {
    context.hideExplain(); runs.length = 0;
    context.cursor = 0; context.requestExplain();
    const a = runs[0];
    context.cursor = 1; context.syncExplain();   // as onCursorChanged does
    assert.equal(context.explainKey, '');
    assert.equal(a.running, false);
    context.requestExplain();
    const b = runs[1];
    for (const step of order) step === 'out' ? out(a, ok('A', 'from A')) : exit(a);
    assert.equal(context.explainPending, true, `late A (${order}) is not applied`);
    exit(b); out(b, ok('B', 'from B'));     // exit before output completes normally
    assert.equal(context.explainText, 'blocked \u00B7 B\nfrom B');
  }

  // No rule: the state alone. Errors and bad output.
  for (const [text, want] of [[ok('', ''), 'blocked'],
                              ['{"ok":false,"error":"agent target w1:p2 not found"}', 'agent target w1:p2 not found'],
                              ['nonsense', 'unexpected output from herdr-sessions']]) {
    context.hideExplain(); runs.length = 0;
    context.requestExplain(); out(runs[0], text); exit(runs[0], 0);
    assert.equal(context.explainText, want);
  }
  context.hideExplain(); runs.length = 0;
  context.requestExplain();
  runs[0].running = false; context.explainStartFailed(runs[0]);
  assert.equal(context.explainText, 'could not start herdr-sessions');

  // Remote rows go through --host; app rows and session rows do nothing.
  context.hideExplain(); runs.length = 0;
  context.sessions = [classic(['w1:p1'], 'razer')];
  context.cursor = 0; context.requestExplain();
  assert.deepEqual(Array.from(runs[0].command), ['herdr-sessions', '--host', 'razer', 'explain', 's1', 'w1:p1']);
  context.hideExplain(); runs.length = 0;
  context.sessions = [classic([])];
  context.cursor = 0; context.requestExplain();
  context.sessions = [{ kind: 'app', name: 'sp', host: '', running: true, agentList: [{ pane: 't1', status: 'blocked' }] }];
  context.cursor = 0; context.requestExplain();
  assert.equal(runs.length, 0, 'session rows and app rows run nothing');

  // A re-sort keeping the agent keeps the block; a same-index swap hides it,
  // and A's late answer after A -> B -> A is dropped.
  context.sessions = [classic(['w1:p1', 'w1:p2'])];
  context.cursor = 0; context.requestExplain();
  const first = runs[0];
  context.sessions = [classic(['w1:p2', 'w1:p1'])]; context.cursor = 1; context.syncExplain();
  assert.notEqual(context.explainKey, '', 're-sort keeps the same agent');
  context.sessions = [classic(['w1:p3', 'w1:p2'])]; context.syncExplain();
  assert.equal(context.explainKey, '', 'same index, other agent: hidden');
  assert.equal(first.destroyed, true);
  context.sessions = [classic(['w1:p1', 'w1:p2'])]; context.cursor = 0; context.requestExplain();
  out(first, ok('stale', 'old')); exit(first);
  assert.equal(context.explainPending, true, 'the first run is dropped even for the same key');
  context.hideExplain();

  // Wiring: each handler calls one function, and a refresh starts nothing.
  runs.length = 0;
  context.applyPayload('{"ok":true,"sessions":[]}', 0);
  assert.equal(runs.length, 0);
  assert.match(modelSource, /onCursorChanged: syncExplain\(\)/);
  assert.match(fnSource('rebuild')[0], /syncExplain\(\)\n  \}$/);
  assert.match(modelSource, /closeConfirm\(\)\n      hideExplain\(\)/);
  assert.match(modelSource, /Component\.onDestruction: \{\n    hideExplain\(\)/);
  assert.match(modelSource, /onStreamFinished: root\.explainStore\(run, "out", text\)/);
  assert.match(modelSource, /onExited: function \(exitCode\) \{ root\.explainStore\(run, "exit", exitCode\) \}/);
  assert.match(modelSource, /createObject\(root, \{ gen: explainGen, key: key, command: command \}\)/);
  console.log('PASS: explain runs per request, drops late and swapped answers, and runs nothing unasked');

  // #45: peek shares that flow, for every kind of agent, and a second press reads again.
  const screen = (output) => JSON.stringify({ ok: true, output });
  const answer = (run, text) => { out(run, text); exit(run); };
  const app = (panes) => ({ kind: 'app', name: 'sp', host: '', running: true,
    agentList: panes.map((pane) => ({ pane, status: 'blocked', title: pane })) });
  const start = (session, cursor = 0) => {
    context.hideExplain(); runs.length = 0; context.sessions = [session]; context.cursor = cursor;
  };
  const live = [context.hcAvailable, context.appStale];
  [context.hcAvailable, context.appStale] = [true, false];
  let clock = '14:32';
  context.peekTime = () => clock;
  for (const [session, want] of [
    [classic(['w1:p1']), ['peek', 's1', 'w1:p1']],
    [classic(['w1:p1'], 'razer'), ['--host', 'razer', 'peek', 's1', 'w1:p1']],
    [app(['t1']), ['app-peek', 't1']], [app(['razer/t2']), ['app-peek', 'razer/t2']]]) {
    start(session); context.requestPeek();
    assert.deepEqual(Array.from(runs[0].command), ['herdr-sessions', ...want]);
  }
  for (const session of [classic([]), classic(['--help']), app(['--help'])]) {
    start(session); context.requestPeek();
    assert.equal(runs.length, 0, 'nothing to read, nothing run');
    assert.equal(context.explainKey, '');
  }
  context.appStale = true; start(app(['t1'])); context.requestPeek(); context.appStale = false;
  assert.equal(runs.length, 0, 'an old desktop-app row is not read');
  assert.equal(context.actionError, 'desktop app is not live');
  context.actionError = '';

  // The time belongs to the text: both stay until the new answer, and change together.
  start(app(['t1', 't2'])); context.requestPeek();
  assert.equal(context.peekNote, 'reading\u2026');
  answer(runs[0], screen('first'));
  assert.equal(context.explainText, 'first');
  assert.equal(context.peekNote, 'last 40 lines \u00B7 14:32 \u00B7 v reads again');
  clock = '14:40'; context.requestPeek();
  assert.equal(runs.length, 2, 'the second press reads again');
  assert.equal(context.explainPending, true);
  assert.equal(context.explainText, 'first');
  assert.match(context.peekNote, /14:32/);
  context.requestPeek();
  answer(runs[1], screen('stale'));
  assert.equal(context.explainText, 'first', 'a read that was replaced does not land');
  answer(runs[2], screen('second'));
  assert.equal(context.explainText, 'second');
  assert.match(context.peekNote, /14:40/);
  context.requestPeek(); answer(runs[3], '{"ok":false,"error":"timed out: read"}');
  assert.equal(context.explainText, 'timed out: read', 'a failure replaces the old text');
  assert.equal(context.peekNote, 'not read \u00B7 v tries again');
  context.requestPeek(); answer(runs[4], 'nonsense');
  assert.equal(context.explainText, 'unexpected output from herdr-sessions');
  context.requestPeek(); answer(runs[5], screen(''));
  assert.equal(context.explainText, 'nothing on its screen');
  // Another agent at the same cursor, and a row that went away.
  context.sessions = [app(['t2', 't1'])]; context.syncExplain();
  assert.equal(context.explainKey, '', 'another desktop-app agent under the cursor: hidden');
  assert.equal(context.peekNote, '');
  context.requestPeek(); context.sessions = [app(['t2', 't9'])]; context.syncExplain();
  assert.notEqual(context.explainKey, '', 'the same agent keeps it');
  context.sessions = []; context.syncExplain();
  assert.equal(context.explainKey, '');

  // v over w and w over v: one block, and the first answer never lands in the second.
  start(classic(['w1:p1'])); context.requestExplain(); context.requestPeek();
  assert.equal(context.explainPeek, true);
  assert.equal(context.explainText, '', "w's text is gone at once");
  answer(runs[0], ok('perm', 'late')); assert.equal(context.explainText, '');
  answer(runs[1], screen('seen')); assert.equal(context.explainText, 'seen');
  context.requestExplain();
  assert.equal(runs.length, 3, 'w over a peek explains, and does not hide');
  assert.equal(context.explainPeek, false); assert.equal(context.peekNote, '');
  context.requestPeek(); context.requestExplain();
  answer(runs[3], screen('late')); assert.equal(context.explainPending, true);
  answer(runs[4], ok('perm', 'why')); assert.equal(context.explainText, 'blocked \u00B7 perm\nwhy');
  context.hideExplain();
  [context.hcAvailable, context.appStale] = live;
  console.log('PASS: peek reads every kind of agent on request; its time and text change together');
}

// #44: the filter. Every word must occur in the row; what is drawn, walked and
// acted on is one list, and what is looked up again later is the whole one.
{
  const agent = (pane, title, status, more) => ({ pane, title, status, ...more });
  const load = () => {
    fresh();
    Object.assign(context, { listed: true, hcAvailable: true, appError: '', appStale: false, appHostSessions: [], hostNames: ['razer'] });
    context.localSessions = [
      { name: 'default', isDefault: true, running: true, agents: 3, blocked: 1, projects: ['billing-api'], agentList: [
        agent('w1:p1', 'Drop the invoice table', 'blocked', { workspace: 'Migration', tab: 'db' }),
        agent('w1:p2', 'Fix (a.*b) parser', 'working'), agent('w1:p3', undefined, 'idle')] },
      { name: '9', running: false, agentList: [] }];
    context.hostSessions = { razer: [{ kind: '', host: 'razer', name: 'train', running: true, agentList: [agent('w1:p1', 'Invoice search', 'done')] }] };
    context.appSessions = [{ kind: 'app', host: '', spaceId: 's', name: 'studio', running: true, blocked: 1, agentList: [
      agent('t1', 'Mix', 'error'), agent('t2', 'Master', 'working')] }];
    context.rebuild();
  };
  const shown = (text) => { context.setFilter(text); return Array.from(context.navRows, (r, i) => {
    const s = context.sessionAt(i), a = context.agentAt(i); return s.name + (a ? '/' + a.pane : ''); }); };
  load();
  const ALL = ['default/w1:p1', 'default/w1:p2', 'default/w1:p3', '9', 'studio/t1', 'studio/t2', 'train/w1:p1'];
  for (const [text, want] of [
    ['', ALL], ['   ', ALL],
    ['razer', ['train/w1:p1']], ['TRAIN', ['train/w1:p1']], ['shared', ALL.slice(0, 3)],
    ['billing', ALL.slice(0, 3)], ['migration', ['default/w1:p1']], ['db', ['default/w1:p1']],
    ['invoice', ['default/w1:p1', 'train/w1:p1']], ['invoice razer', ['train/w1:p1']], ['razer invoice', ['train/w1:p1']],
    ['needs you', ['default/w1:p1']], ['blocked', ['default/w1:p1']], ['ready', ['default/w1:p3']], ['error', ['studio/t1']],
    ['stopped', ['9']], ['workspace 9', ['9']], ['desktop app', ['studio/t1', 'studio/t2']],
    ['.*', ['default/w1:p2']], ['(', ['default/w1:p2']], ['[', []], ['nothing like it', []],
  ]) assert.deepEqual(shown(text), want, JSON.stringify(text));
  assert.equal(context.emptyText(), 'Nothing matches. Esc clears the filter.');
  assert.equal(context.cursor, -1);
  assert.deepEqual(shown(''), ALL);
  assert.ok(context.cursor >= 0, 'clearing selects a row again');
  assert.equal(context.filterNote(), '');

  // The rest of a filtered session stays as it was, and so do the totals.
  shown('invoice');
  assert.equal(context.sessions[0].agents, 3); assert.equal(context.sessions[0].rowId, context.allSessions[0].rowId);
  assert.equal(context.sessions[1].kind, '', 'a remote row keeps its empty kind');
  assert.equal(context.allSessions[0].agentList.length, 3, 'the whole list is not touched');
  assert.equal(context.agentCount, 3); assert.equal(context.blockedCount, 2);
  assert.equal(context.filterNote(), '2 of 7 \u00b7 1 hidden needs you', 'the app error counts, as on the badge');
  assert.equal(context.filterNote(true), '2/7 \u25b21', 'the short one, for a small card');
  shown('stopped'); assert.equal(context.filterNote(), '1 of 7 \u00b7 3 hidden need you');

  // Typing: the row stays selected while it matches, else the loudest is.
  load(); context.cursor = 1; shown('parser'); assert.equal(context.agentAt(context.cursor).pane, 'w1:p2');
  load(); context.cursor = 1; shown('invoice'); assert.equal(context.agentAt(context.cursor).pane, 'w1:p1');

  // A poll takes the selected row out: nothing is selected, and stays so.
  load(); shown('working'); context.cursor = context.navRows.findIndex((r, i) => context.agentAt(i).pane === 't2');
  context.cursorPlaced = true;
  context.localSessions[0].agentList.push(agent('w1:p4', 'x', 'working'));
  context.appSessions = [{ ...context.appSessions[0], agentList: [agent('t2', 'Master', 'idle'), agent('t3', 'New', 'working')] }];
  for (let i = 0; i < 2; i++) {
    context.rebuild();
    assert.equal(context.cursor, -1, 'poll ' + i);
    context.requestInterrupt(); context.requestExplain(); context.requestPrompt(); context.activateCursor();
    assert.equal(context.actionProc.running, false); assert.equal(context.confirmOpen, false);
  }
  context.moveCursor(1); assert.equal(context.cursor, 0, 'the arrows start again');
  // Without a filter the old rule stays.
  load(); context.cursorPlaced = true; context.cursor = 6; context.hostSessions = {}; context.rebuild();
  assert.equal(context.cursor, 5);

  // Two agents herdr gave no pane look the same: neither may stand in for the other.
  load(); context.appSessions = []; context.hostSessions = {};
  context.localSessions = [{ name: 'n', running: true, agentList: [agent('', 'Alice', 'working'), agent('', 'Bob', 'working')] }];
  context.rebuild(); context.setFilter('working'); context.cursor = 0; context.cursorPlaced = true;
  context.localSessions[0].agentList[0].status = 'idle'; context.rebuild();
  assert.equal(context.cursor, -1, 'Bob is not Alice');
  load(); context.localSessions = [{ name: 'n', running: true, agentList: [agent('', 'Alice', 'working')] }];
  context.rebuild(); context.setFilter('alice'); context.rebuild();
  assert.equal(context.agentAt(context.cursor).title, 'Alice', 'the only one without a pane is kept');

  // Typing lands on an error before an idle row.
  load(); context.localSessions = [{ name: 'n', running: true, agentList: [
    agent('w1:p1', 'other', 'working'), agent('w1:p2', 'match a', 'idle'), agent('w1:p3', 'match b', 'error')] }];
  context.appSessions = []; context.hostSessions = {}; context.rebuild(); context.cursor = 0; context.setFilter('match');
  assert.equal(context.agentAt(context.cursor).pane, 'w1:p3');

  // A question outlives its row leaving the filter, and names what is hidden.
  load(); shown('blocked'); context.askKill(context.sessionAt(0));
  assert.match(context.confirmMessage(), /The filter hides 2 of its agents\.$/);
  context.localSessions[0].agentList[0].status = 'idle'; context.rebuild();
  assert.equal(context.sessions.length, 0);
  assert.match(context.confirmMessage(), /The filter hides 3 of its agents\.$/);
  context.confirmPending();
  assert.deepEqual(Array.from(context.killProc.command), ['herdr-sessions', 'kill', 'default']);
  load(); context.askKill(context.sessionAt(0)); assert.doesNotMatch(context.confirmMessage(), /filter/); context.closeConfirm();
  load(); shown('studio error'); context.cursor = 0; context.askKill(context.sessionAt(0));
  context.appSessions[0].agentList[0].status = 'working'; context.rebuild(); context.confirmPending();
  assert.equal(context.killProc.command[2], 't1');

  load(); context.setFilter('zzz'); context.localSessions = []; context.appSessions = []; context.hostSessions = {}; context.rebuild();
  assert.notEqual(context.emptyText(), 'Nothing matches. Esc clears the filter.', 'no rows at all has its own reasons');
  assert.match(modelSource, /closeConfirm\(\)\n      hideExplain\(\)\n      setFilter\(""\)/, 'closing clears it');
  context.setFilter('');
}
console.log('PASS: the filter leaves matching rows, and no key acts on another one');

// #44: Tab. Blocked, then errors, then done, each in the order drawn; around and around.
{
  fresh();
  const load = (...statuses) => {
    context.setFilter('');
    context.localSessions = statuses.map((list, i) => ({ name: 's' + i, running: true,
      agentList: list.map((status, j) => ({ pane: `w${i}:p${j}`, title: status, status })) }));
    context.rebuild(); context.cursorPlaced = true;
  };
  const at = () => { const a = context.agentAt(context.cursor); return a ? a.pane : ''; };
  const walk = (dir, n) => Array.from({ length: n }, () => { context.jumpCursor(dir); return at(); });
  const mixed = [['done', 'idle', 'blocked'], [], ['error', 'working', 'done'], ['blocked']];
  const order = ['w0:p2', 'w3:p0', 'w2:p0', 'w0:p0', 'w2:p2'];
  load(...mixed); context.cursor = 1;
  assert.deepEqual(walk(1, 6), [...order, order[0]], 'forward, and around');
  load(...mixed); context.cursor = 1;
  assert.deepEqual(walk(-1, 6), [...order.slice().reverse(), order[4]], 'back, and around');
  load(...mixed); context.cursor = -1; assert.deepEqual(walk(1, 1), ['w0:p2'], 'from no row');
  load(['idle', 'done']); context.cursor = 0; assert.deepEqual(walk(1, 2), ['w0:p1', 'w0:p1'], 'only one');
  load(['idle', 'working']); context.cursor = 1; assert.deepEqual(walk(1, 1), ['w0:p1'], 'none: it stays');
  load(); context.cursor = -1; context.jumpCursor(1); assert.equal(context.cursor, -1);
  load(...mixed); context.setFilter('s2'); assert.equal(at(), 'w2:p0', 'typing lands on the error');
  assert.deepEqual(walk(1, 3), ['w2:p2', 'w2:p0', 'w2:p2'], 'only what the filter shows');
  context.setFilter('');
}
console.log('PASS: Tab visits who needs you, blocked first');
