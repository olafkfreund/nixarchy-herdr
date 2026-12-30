// Run with: node tests/host-view.cjs
// HostView.qml: its rows, its selection, and what it makes of an answer.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const read = (f) => fs.readFileSync(`${__dirname}/../${f}`, 'utf8');
const source = read('HostView.qml');
const c = { calls: [], JSON, Object, Array, Math, ListView: { Contain: 1 } };
c.view = c;
c.Qt = { callLater: (f, ...a) => f(...a), AltModifier: 1, MetaModifier: 2 };
c.HerdrStore = { hostNames: ['a', 'b'] };
c.panel = { script: 's', launched: [], started: true, plain: (s) => String(s || '').replace(/[<>]/g, ''),
  launch(action, host, name) { this.launched.push(`${action} ${name}`); return this.started; } };
c.list = { positionViewAtIndex() {} };
c.pointerGate = { reset() {} };
c.question = { forceActiveFocus() {} };
c.forceActiveFocus = () => {};
c.closed = () => {}; c.added = () => c.calls.push('added'); c.nameRequested = () => c.calls.push('name');
const run = () => ({ running: false, open: false, begun: [], begin(w) { this.begun.push(w.join(' ')); this.running = this.open = true; },
  end() { this.running = this.open = false; } });
c.lookProc = run();
const slots = [run(), run(), run(), run()];
c.slots = { count: 4, objectAt: (i) => slots[i] };
Object.assign(c, { opened: false, suggestions: [], looking: false, lookAgain: false, results: {}, runs: {}, queue: [],
  lastRun: 0, change: null, confirmName: '', message: '', selected: '', lastIndex: -1, justAdded: '', listedBefore: [] });
vm.createContext(c);
for (const m of source.matchAll(/\n  function (\w+)\([^]*?(?:\n  \}|\}(?=\n))/g)) {
  const text = m[0].split('\n').length === 2 ? m[0] : source.slice(m.index).match(/\n  function [^]*?\n  \}/)[0];
  vm.runInContext(text, c);
}
const store = read('HerdrStore.qml');
for (const name of ['validHostName', 'hostReason'])
  vm.runInContext(store.match(new RegExp('  function ' + name + '\\([^]*?\\n  \\}'))[0], c);
c.HerdrStore.validHostName = c.validHostName; c.HerdrStore.hostReason = c.hostReason;
Object.defineProperty(c, 'rows', { get: () => c.rowsFor(c.HerdrStore.hostNames, c.suggestions) });
const plain = (x) => JSON.parse(JSON.stringify(x));
const suggest = (...names) => c.applySuggestions(JSON.stringify({ ok: true, hosts: names.map((name) => ({ name, from: ['hc'], offline: false })) }), 0);

// opening: only the listed hosts are tested
c.start();
assert.deepEqual(slots.flatMap((s) => s.begun), ['s --host a health', 's --host b health']);
assert.deepEqual(c.lookProc.begun, ['s hosts-suggest']);
c.lookProc.end(); suggest('b', 'c', 'd'); c.rowsMoved();
assert.deepEqual(plain(c.rows.map((r) => [r.name, r.listed, r.first])),
  [['a', true, false], ['b', true, false], ['c', false, true], ['d', false, false]]);
assert.equal(slots.flatMap((s) => s.begun).length, 2, 'a suggestion is not contacted');
console.log('PASS: your hosts first, then suggestions, and only yours are tested');

// an answer
const good = '{"ok":true,"version":"0.9.5","config":"ok","note":""}';
const answer = (i, text, code = 0) => { const s = slots[i]; s.end(); c.applyHealth(s.name, s.run, text, code); };
const row = (name) => c.rows.find((r) => r.name === name);
assert.equal(c.detailOf(row('a'), c.results), 'testing…');
answer(0, good);
assert.equal(c.detailOf(row('a'), c.results), 'herdr 0.9.5 · config ok');
assert.equal(c.markOf(row('a'), c.results), '●');
for (const [text, code, want, mark] of [
  ['{"ok":true,"version":"0.9.5","config":"issues","note":"bad <key>"}', 0, 'herdr 0.9.5 · config has issues: bad key', '▲'],
  ['{"ok":true,"version":"<x>","config":"unknown","note":""}', 0, 'herdr answers · config not checked', '●'],
  ['{"ok":false,"error":"b: ssh login refused"}', 0, 'ssh login refused; run ssh b once in a terminal', '✕'],
  ['{"ok":false,"error":"b: host key not accepted"}', 0, 'host key not accepted; run ssh b once in a terminal', '✕'],
  ['{"ok":false,"error":"b timed out"}', 0, 'timed out', '✕'],
  ['{"ok":false,"error":"b: herdr is not installed"}', 0, 'herdr is not installed', '✕'],
  ['{"ok":true,"config":"fine"}', 0, 'unexpected output from b', '✕'],
  ['', 0, 'unexpected output from b', '✕'], [good, 1, 'herdr-sessions exited with code 1', '✕'],
]) {
  c.test('b'); const i = slots.findIndex((s) => s.open && s.name === 'b' && s.run === c.runs.b);
  const at = i >= 0 ? i : (slots.filter((s) => s.open).forEach((s) => { s.end(); }), c.pump(), slots.findIndex((s) => s.open && s.run === c.runs.b));
  answer(at, text, code);
  assert.equal(c.detailOf(row('b'), c.results), want, text);
  assert.equal(c.markOf(row('b'), c.results), mark, text);
}
const long = c.readHealth('b', JSON.stringify({ ok: true, version: '1', config: 'issues', note: 'x'.repeat(999) }), 0);
assert.equal(long.note.length, 200);
console.log('PASS: answers are checked, cleaned and cut, and say what to do');

// late answers
c.test('a'); const old = { name: 'a', run: c.runs.a }; c.test('a');
c.applyHealth(old.name, old.run, good, 0);
assert.equal(c.results.a.state, 'testing', 'an answer to an older test is dropped');
slots.forEach((s) => s.end()); c.queue = [];
c.HerdrStore.hostNames = ['b']; c.suggestions = []; c.rowsMoved();
assert.equal(c.results.a, undefined);
c.applyHealth('a', c.runs.a, good, 0);
assert.equal(c.results.a, undefined, 'an answer for a removed host is dropped');
console.log('PASS: late answers are dropped');

// at most four at once, and all of them in the end
slots.forEach((s) => { s.end(); s.begun = []; });
c.HerdrStore.hostNames = Array.from({ length: 11 }, (_, i) => `h${i}`); c.rowsMoved();
c.HerdrStore.hostNames.forEach((n) => c.test(n));
assert.equal(slots.filter((s) => s.open).length, 4); assert.equal(c.queue.length, 7);
for (let i = 0; i < 11; i++) { answer(slots.findIndex((s) => s.open), good); assert.ok(slots.filter((s) => s.open).length <= 4); }
assert.equal(slots.flatMap((s) => s.begun).length, 11);
assert.ok(c.HerdrStore.hostNames.every((n) => c.results[n].state === 'ok'));
console.log('PASS: four tests at once');

// a host that leaves the list is not contacted, also when it comes back as a suggestion
slots.forEach((s) => { s.end(); s.begun = []; });
c.HerdrStore.hostNames.forEach((n) => c.test(n));
const gone = slots.find((s) => s.name === 'h1');
c.suggestions = ['h1', 'h9'].map((name) => ({ name, from: [], offline: false })); c.test('h1');
c.HerdrStore.hostNames = c.HerdrStore.hostNames.filter((n) => n !== 'h1' && n !== 'h9'); c.rowsMoved();
gone.end(); c.applyHealth('h1', gone.run, good, 0);
for (let i = 0; i < 20 && slots.some((s) => s.open); i++) answer(slots.findIndex((s) => s.open), good);
assert.ok(!slots.some((s) => s.begun.includes('s --host h9 health')), 'h9 was only queued');
assert.equal(c.results.h1, undefined); assert.equal(c.queue.length, 0);
c.test('h9'); assert.ok(slots.some((s) => s.begun.includes('s --host h9 health')), 'asked for, it is');
slots.forEach((s) => s.end()); c.suggestions = [];
console.log('PASS: a removed host is not contacted');

// names from the script are checked again
c.applySuggestions(JSON.stringify({ ok: true, hosts: [{ name: '-x' }, { name: 'constructor' }, null, { name: 'ok', from: ['hc', '<b>'], offline: 'x' }] }), 0);
assert.deepEqual(plain(c.suggestions), [{ name: 'ok', offline: false, from: ['hc'] }]);
for (const bad of ['', '{}', '{"ok":true,"hosts":7}', '{"ok":false,"error":"x"}']) {
  c.message = ''; c.applySuggestions(bad, 0);
  assert.equal(c.message, 'could not read the suggestions');
  assert.equal(c.suggestions.length, 1, 'the old ones stay');
}
c.message = '';
console.log('PASS: suggestions are checked');

// the selection is a name
c.HerdrStore.hostNames = ['a', 'b', 'd']; c.suggestions = []; c.rowsMoved(); c.select(1);
c.HerdrStore.hostNames = ['0', 'a', 'b', 'd']; c.rowsMoved();
assert.equal(c.selected, 'b'); c.move(1); assert.equal(c.selected, 'd'); c.move(1); assert.equal(c.selected, 'd');
c.select(2); c.HerdrStore.hostNames = ['0', 'a', 'd']; c.rowsMoved();
assert.equal(c.selected, '', 'gone: nothing is selected');
c.panel.launched = []; slots.forEach((s) => { s.end(); s.begun = []; });
c.activate(); c.askRemove(); c.handleTextKey('t', 0);
assert.equal(c.confirmName, ''); assert.equal(c.panel.launched.length + slots.flatMap((s) => s.begun).length, 0);
c.move(1); assert.equal(c.selected, 'd', 'moving goes on from there');
console.log('PASS: the selection never moves to another host by itself');

// one change at a time
c.askRemove(); assert.equal(c.confirmName, 'd'); c.endConfirm();
assert.equal(c.save('hosts-add', 'new'), true);
assert.equal(c.save('hosts-add', 'other'), false); c.askRemove(); assert.equal(c.confirmName, '');
c.calls = []; c.handleTextKey('n', 0); assert.deepEqual(c.calls, []);
assert.deepEqual(c.panel.launched, ['hosts-add new']);
c.saved('hosts-add', true); assert.deepEqual(c.calls, ['added']);
assert.equal(slots.flatMap((s) => s.begun).length, 0, 'not tested before the store has it');
c.HerdrStore.hostNames = ['0', 'a', 'd', 'new']; c.rowsMoved(); ['0', 'a', 'd'].forEach((n) => c.setResult(n, { state: 'ok' })); c.hostsArrived();
assert.deepEqual(slots.flatMap((s) => s.begun), ['s --host new health']); assert.equal(c.selected, 'new');
for (const bad of ['user@x', '-x', 'constructor', 'a b']) { assert.equal(c.save('hosts-add', bad), false); assert.equal(c.message, 'not a host name'); }
assert.equal(c.panel.launched.length, 1);
c.panel.started = false; assert.equal(c.save('hosts-add', 'busy'), false); assert.equal(c.change, null);
c.panel.started = true; c.save('hosts-add', 'x1'); c.calls = []; c.saved('hosts-add', false);
assert.equal(c.change, null); assert.deepEqual(c.calls, [], 'a failure leaves the line open');
console.log('PASS: one change at a time, by checked names');

// closing
c.HerdrStore.hostNames.forEach((n) => c.test(n)); c.lookProc.running = true; c.stop();
assert.ok(slots.every((s) => !s.running) && !c.lookProc.running && c.queue.length === 0);
slots.forEach((s) => { s.begun = []; s.open = false; }); c.pump(); c.test('a');
assert.equal(slots.flatMap((s) => s.begun).length, 0, 'nothing starts after closing');

// source
assert.equal((source.match(/\bText \{/g) || []).length, (source.match(/textFormat: Text\.PlainText/g) || []).length, 'plain text everywhere');
assert.ok(!/hostsRequested/.test(read('Panel.qml')), 'the bar panels do not open it');
console.log('PASS: closing ends everything, and the bar never opens the view');
