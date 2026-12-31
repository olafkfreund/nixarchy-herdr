// Run with: node tests/settings-view.cjs
// The settings file's rules, and which change of an agent is worth an alert.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const store = fs.readFileSync(`${__dirname}/../HerdrStore.qml`, 'utf8');
const sent = [], written = [];
const c = {
  anyLocalAttached: true, anyOpen: false, demandBlocked: 0, demandWorking: 0,
  Quickshell: { execDetached: (argv) => sent.push(argv) },
  Qt: { callLater: (f) => f() },
  settingsFile: { setText: (t) => written.push(t), reload() { c.reloads++; c.settingsReading = c.slowRead; } }, reloads: 0, slowRead: false,
  settingsReading: false, settingsReadAgain: false, settingsMissing: false,
  settingsPending: null, settingsSaveError: '', alertKept: { list: null, app: null },
};
vm.createContext(c);
c.settingChoices = vm.runInContext(store.match(/settingChoices: (\(\{[^]*?\}\))/)[1], c);
for (const name of ['sessionKey', 'agentKey', 'sessionLabel', 'cleanTitle', 'pollInterval', 'parseSettings', 'applySettings',
                    'settingsReload', 'settingsLoaded', 'changeSetting', 'settingsSaved', 'alertChanges', 'alertFor', 'alertText']) {
  const m = store.match(new RegExp('  function ' + name + '\\([^)]*\\) \\{\\n[^]*?\\n  \\}'));
  assert.ok(m, `Missing HerdrStore function: ${name}`);
  vm.runInContext(m[0], c);
}
const same = (got, want, why) => assert.deepEqual(JSON.parse(JSON.stringify(got)), want, why);
const off = { notify: 'off', refresh: 'normal', motion: 'system' };

// ---- the file ----
same(c.parseSettings(null), { data: {}, values: off, error: '' }, 'no file means the defaults');
same(c.parseSettings('{}').values, off);
same(c.parseSettings('{"notify":"all","refresh":"fast","motion":"off","x":1}'),
  { data: { notify: 'all', refresh: 'fast', motion: 'off', x: 1 }, values: { notify: 'all', refresh: 'fast', motion: 'off' }, error: '' });
for (const text of ['', '{', '[]', 'null', '3', '"off"']) {
  const p = c.parseSettings(text);
  assert.equal(p.data, null, text);
  same(p.values, off);
  assert.equal(p.error, 'herdr-settings.json is not a JSON object');
}
{
  const p = c.parseSettings('{"notify":"<b>","refresh":["slow"],"motion":"off"}');
  same(p.values, { ...off, motion: 'off' }, 'one mistake leaves the others alone');
  assert.equal(p.error, 'herdr-settings.json: unknown value for notify, refresh', 'the value is not repeated');
}
console.log('PASS: the settings file: defaults, values, mistakes');

c.applySettings('{"x":[1],"refresh":"slow"}');
assert.equal(c.changeSetting('notify', 'blocked'), true);
assert.equal(c.settings.notify, 'off', 'not in force before it is in the file');
assert.equal(c.changeSetting('motion', 'off'), false, 'one save at a time');
same(JSON.parse(written.pop()), { x: [1], refresh: 'slow', notify: 'blocked' }, 'other keys stay');
c.settingsSaved(true);
assert.equal(c.settings.notify, 'blocked');
assert.equal(c.changeSetting('notify', 'all'), true); c.settingsSaved(false); written.pop();
assert.equal(c.settings.notify, 'blocked', 'a failed save changes nothing');
assert.equal(c.settingsSaveError, 'could not write herdr-settings.json');
for (const [k, v] of [['notify', 'loud'], ['hosts', 'off'], ['constructor', 'off'], ['toString', '']])
  assert.equal(c.changeSetting(k, v), false, k);
c.applySettings('{"__proto__":{"keep":1},"notify":"off"}');
c.changeSetting('notify', 'all');
assert.equal(written.pop(), '{\n  "__proto__": {\n    "keep": 1\n  },\n  "notify": "all"\n}\n', 'every key stays');
c.settingsSaved(true);
c.slowRead = true; c.settingsReload(); c.slowRead = false;
assert.equal(c.changeSetting('notify', 'off'), false, 'not from what an unfinished read will replace');
assert.match(c.settingsSaveError, /press again/);
c.settingsLoaded('{}');
c.settingsLoaded(null, true);
assert.equal(c.settingsError, 'could not read herdr-settings.json');
assert.equal(c.changeSetting('notify', 'all'), false, 'an unreadable file is not a missing one');
c.settingsLoaded(null);
assert.equal(c.settingsError, '');
assert.equal(written.length, 0);
c.applySettings('[]');
assert.equal(c.changeSetting('notify', 'off'), false);
assert.match(c.settingsSaveError, /repair or delete/);
assert.equal(written.length, 0, 'a file that is no object is not written over');
c.reloads = 0;
c.applySettings(null); c.changeSetting('motion', 'off'); c.settingsReload();
assert.equal(c.reloads, 0, 'no read during a save: it would never answer');
c.settingsSaved(true);
assert.equal(c.reloads, 1, 'one read after it');
console.log('PASS: saving a setting');

for (const [refresh, busy, idle] of [['normal', 5000, 20000], ['slow', 15000, 60000], ['fast', 2000, 10000]]) {
  c.settings = { ...off, refresh };
  c.demandWorking = 1; assert.equal(c.pollInterval(), busy);
  c.demandWorking = 0; assert.equal(c.pollInterval(), idle);
  c.anyOpen = true; assert.equal(c.pollInterval(), 3000, 'an open surface keeps its rate'); c.anyOpen = false;
}
console.log('PASS: the refresh times');

// ---- the alert rule ----
const agent = (pane, status, seq, title = pane) => ({ pane, status, seq, title });
const ses = (name, agentList, more = {}) => ({ name, host: '', running: true, readable: true, hiddenAgents: 0, agentList, ...more });
const app = (spaceId, agentList, more = {}) => ses('space', agentList, { kind: 'app', spaceId, ...more });
const start = (notify = 'all') => { c.alertKept = { list: null, app: null }; c.settings = { ...off, notify }; c.anyLocalAttached = true; };
const answer = (source, sessions, more = {}) => {
  sent.length = 0;
  c.alertFor(source, { ok: true, sessions, ...more });
  return sent.map((a) => a[5]);
};
const list = (...a) => answer('list', a);

start();
same(list(ses('s', [agent('p1', 'blocked', 4)])), [], 'what already waits at the start');
same(list(ses('s', [agent('p1', 'blocked', 4)])), []);
same(list(ses('s', [agent('p1', 'working', 5)])), []);
same(list(ses('s', [agent('p1', 'blocked', 6)])), ['Herdr: p1 needs you']);
same(list(ses('s', [agent('p1', 'blocked', 6)])), [], 'once');
same(list(ses('s', [agent('p1', 'done', 7)])), ['Herdr: p1 is done']);
same(list(ses('s', [agent('p1', 'blocked', 8)])), ['Herdr: p1 needs you'], 'done and then a question');
same(list(ses('s', [agent('p1', 'blocked', 8), agent('p2', 'blocked', 1)])), ['Herdr: p2 needs you'], 'a new agent that asks at once');
same(list(ses('s', []), ses('t', [agent('p1', 'blocked', 1)])), [], 'a session never seen');
console.log('PASS: a real change alerts once');

start();
list(ses('s', [], { readable: false }));
same(list(ses('s', [agent('p1', 'blocked', 4)])), [], 'readable only now');
same(list(ses('s', [], { readable: false })), []);
same(list(ses('s', [agent('p1', 'blocked', 4)])), [], 'unreadable in between');
same(list(ses('s', [], { readable: false })), []);
same(list(ses('s', [agent('p1', 'done', 5)])), ['Herdr: p1 is done'], 'a change in between is still told');
start();
list(ses('s', [agent('p1', 'blocked', 4), agent('p2', 'idle', 1)]));
list(ses('s', [agent('p2', 'idle', 1)], { hiddenAgents: 1 }));
same(list(ses('s', [agent('p1', 'blocked', 4), agent('p2', 'idle', 1)])), [], 'cut from a long list and back');
answer('list', [], { hidden: 1 });
same(list(ses('s', [agent('p1', 'blocked', 4), agent('p2', 'idle', 1)])), [], 'its session cut from the list and back');
list();
same(list(ses('s', [agent('p1', 'blocked', 9)])), [], 'a session that ended is forgotten');
console.log('PASS: an incomplete answer alerts nothing');

start();
answer('app', [app('a', [agent('t1', 'error', 100), agent('t2', 'idle', 200)])]);
same(answer('app', [app('a', [agent('t1', 'blocked', 100), agent('t2', 'done', 200)])]), [], 'only the status shown changed');
same(answer('app', [app('b', [agent('t1', 'blocked', 100)]), app('a', [agent('t2', 'done', 200)])]), [], 'moved to another space');
same(answer('app', [app('a', [agent('t1', 'blocked', 300), agent('t2', 'done', 200)])]), [], 'the same status again');
same(answer('app', [app('a', [agent('t1', 'done', 400), agent('t2', 'done', 200)])]), ['Herdr: t1 is done']);
same(answer('app', [app('a', [], { host: 'razer' }), app('x', [agent('razer/t1', 'blocked', 1)], { host: 'razer' })]), []);
same(list(ses('s', [agent('p1', 'blocked', 1)])), [], 'each source starts by itself');
start();
answer('app', [app('a', [agent('t1', 'idle', 1)], { hiddenAgents: 1 }), app('b', [agent('t2', 'idle', 1)])]);
same(answer('app', [app('a', [agent('t1', 'idle', 1)]), app('b', [agent('t2', 'idle', 1), agent('t9', 'blocked', 1)])]), [], 'from the hidden rows of another space');
same(answer('app', [app('a', [agent('t1', 'idle', 1)]), app('b', [agent('t3', 'blocked', 1)])]), ['Herdr: t3 needs you'], 'new when nothing was hidden');
console.log('PASS: the desktop app, and other machines');

start('blocked');
list(ses('s', [agent('p1', 'working', 1), agent('p2', 'working', 1)]));
same(list(ses('s', [agent('p1', 'done', 2), agent('p2', 'blocked', 2)])), ['Herdr: p2 needs you'], 'needs you only');
start('off');
list(ses('s', [agent('p1', 'working', 1)]));
same(list(ses('s', [agent('p1', 'blocked', 2)])), [], 'off');
c.settings = { ...off, notify: 'all' };
same(list(ses('s', [agent('p1', 'blocked', 2)])), [], 'turning them on is quiet about what waits');
c.anyLocalAttached = false;
same(list(ses('s', [agent('p1', 'done', 3)])), [], 'no bar widget');
c.anyLocalAttached = true;
same(list(ses('s', [agent('p1', 'done', 3)])), []);
same(answer('list', [ses('s', [agent('p1', 'working', 8)])], { demo: true }), []);
same(list(ses('s', [agent('p1', 'blocked', 9)])), [], 'after the demo it starts anew');
console.log('PASS: off, needs you, the bar widget and the demo');

// ---- the words ----
const text = (...list) => JSON.parse(JSON.stringify(c.alertText(list.map(([status, title, name = 's']) =>
  ({ status, title, session: { name, host: '', isDefault: name === 'default' } })))));
assert.equal(c.alertText([]), null);
same(text(['blocked', '⠋ Migration', '3']), { summary: 'Herdr: Migration needs you', body: 'In Workspace 3' });
same(text(['done', '', 'default']), { summary: 'Herdr: an agent is done', body: 'In Shared session' });
same(text(['done', 'A'], ['blocked', 'B'], ['done', 'C']),
  { summary: 'Herdr: 1 agent needs you, 2 are done', body: '• B in s\n• A in s\n• C in s' });
same(text(['done', 'A'], ['done', 'B']), { summary: 'Herdr: 2 agents are done', body: '• A in s\n• B in s' });
same(text(...['A', 'B', 'C', 'D', 'E'].map((t) => ['blocked', t])),
  { summary: 'Herdr: 5 agents need you', body: '• A in s\n• B in s\n• C in s\nand 2 more' });
assert.equal(text(['blocked', '<b>x</b> &lt;i&gt;']).summary, 'Herdr: ‹b›x‹/b› lt;igt; needs you');
assert.equal(text(['blocked', 'a\nb\u001b[31m\u0085c']).summary, 'Herdr: a b [31m c needs you');
assert.equal(Array.from(text(['blocked', '😀'.repeat(200)]).summary).length, 'Herdr:  needs you'.length + 80);
start();
list(ses('-A x', [agent('p', 'idle', 1)]));
list(ses('-A x', [agent('p', 'blocked', 2, '-A x')]));
same(sent[0], ['omarchy-notification-send', '-u', 'normal', '--app-name', 'Herdr', 'Herdr: -A x needs you', 'In -A x']);
// The body is read as markup, and as an option if it looks like one: a title may be neither, nor a link.
same(text(['blocked', '--image=/x <b>&amp; https://a.b/c'], ['blocked', '--exec']).body.split('\n'),
  ['• --image=/x ‹b›amp; https:∕∕a.b/c in s', '• --exec in s']);
assert.ok(!/[<>&]|:\/\//.test(text(['blocked', '<a href="http://x">&']).summary));
// So is the name of a space in the desktop app.
same(text(['blocked', 'A', '<b>https://a.b</b>']).body, 'In ‹b›https:∕∕a.b‹/b›');
same(text(['blocked', 'A', '<b>&http://c'], ['done', 'B']).body, '• A in ‹b›http:∕∕c\n• B in s');
console.log('PASS: a notification is plain text and never an option');
