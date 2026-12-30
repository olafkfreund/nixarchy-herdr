// Run with: node tests/ui-card.cjs
// Card.qml: key routing, destroy key, scroll arithmetic, and source checks.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const source = fs.readFileSync(`${__dirname}/../Card.qml`, 'utf8');
const calls = [];
const rec = (name) => (...a) => calls.push([name, ...a]);
const panel = {
  cursor: 0, pinnable: true, session: { kind: 'classic', running: true },
  sessionAt() { return this.session; }, agentAt: () => ({ pane: 't2' }), focusAgent: rec('focus'),
  openSession: rec('open'), askKill: rec('kill'), askDelete: rec('delete'), close: rec('close'),
  togglePin: rec('pin'), refresh: rec('refresh'), requestNew: rec('new'), requestPrompt: rec('prompt'),
  requestInterrupt: rec('interrupt'), requestExplain: rec('explain'), requestPeek: rec('peek'), hostsRequested: rec('hosts'), textBigger: rec('bigger'), textSmaller: rec('smaller'),
  textReset: rec('reset'),
};
const ctx = {
  card: null, deleteRequested() { ctx.destroyCursor(); }, panel, Qt: { AltModifier: 0x08000000, MetaModifier: 0x10000000, ShiftModifier: 0x02000000,
    resolvedUrl: (p) => ({ toString: () => `file:///x/${p}` }) },
  Quickshell: { execDetached: rec('exec') },
};
ctx.card = ctx; ctx.openFilter = rec('filter');
vm.createContext(ctx);
vm.runInContext('function destroyCursor() ' + source.match(/onDeleteRequested: (\{[^]*?\n  \})/)[1], ctx);
for (const name of ['scrollTarget', 'openKeys', 'handleTextKey']) {
  const m = source.match(new RegExp('  function ' + name + '\\([^]*?\\n  \\}'));
  assert.ok(m, `Missing function: ${name}`);
  vm.runInContext(m[0], ctx);
}
const key = (t, mods = 0) => { calls.length = 0; ctx.handleTextKey(t, mods); return calls.map((c) => c[0]).join(','); };

// key routing
for (const [t, want] of [['+', 'bigger'], ['=', 'bigger'], ['-', 'smaller'], ['0', 'reset'],
                         ['o', 'open'], ['p', 'pin'], ['r', 'refresh'], ['n', 'new'], ['a', 'prompt'],
                         ['i', 'interrupt'], ['w', 'explain'], ['v', 'peek'], ['m', 'hosts'], ['/', 'filter'], ['K', 'kill']]) {
  assert.equal(key(t), want, t);
  assert.equal(key(t, ctx.Qt.ShiftModifier), want, `shift ${t}`);
  assert.equal(key(t, ctx.Qt.AltModifier), '', `alt ${t}`);
  assert.equal(key(t, ctx.Qt.MetaModifier), '', `meta ${t}`);
}
assert.equal(key('?'), 'exec,close', 'the sheet starts before the surface closes');
assert.equal(calls[0][1][0], '/x/bin/herdr-menu-keys');
assert.ok(!calls.some((c) => c[0] === 'pin'), '? never pins');
panel.pinned = true; assert.equal(key('?'), 'exec', 'a pinned card stays open for ?'); panel.pinned = false;
key('p'); assert.deepEqual(calls[0], ['pin', true]);
panel.pinnable = false; assert.equal(key('p'), ''); panel.pinnable = true;

// x / K: running, stopped, app
for (const [session, want] of [[{ kind: 'classic', running: true }, 'kill'],
                               [{ kind: 'classic', running: false }, 'delete'],
                               [{ kind: 'app', running: true }, 'kill'],
                               [{ kind: 'app', running: false }, 'kill']]) {
  panel.session = session;
  calls.length = 0; ctx.destroyCursor();
  assert.equal(calls.map((c) => c[0]).join(','), want, JSON.stringify(session));
  assert.equal(key('K'), want);
  assert.equal(key('o'), session.kind === 'app' ? 'focus' : 'open');
}
panel.session = null; calls.length = 0; ctx.destroyCursor(); assert.equal(calls.length, 0);

// scroll arithmetic: contentY, height, top, bottom, originY, contentHeight
const st = (...a) => ctx.scrollTarget(...a);
assert.equal(st(100, 100, 20, 40, 0, 1000), 20, 'above');
assert.equal(st(0, 100, 150, 180, 0, 1000), 80, 'below');
assert.equal(st(50, 100, 60, 90, 0, 1000), 50, 'inside');
assert.equal(st(0, 100, 200, 400, 0, 1000), 200, 'taller than the view aligns its top');
assert.equal(st(0, 100, 990, 1000, 0, 1000), 900, 'clamped at the end');
assert.equal(st(50, 100, -20, -5, 0, 1000), 0, 'clamped at the origin');
assert.equal(st(0, 100, 10, 20, 0, 50), 0, 'content shorter than the view');

// source checks
assert.ok(!/Qt\.darker\(/.test(source), 'no Qt.darker');
assert.ok(!/\b(column|columnOpen|columnRow|columnDestroy|lastColumnFor|moveColumn|cycleColumn|clampColumn|cursorInBody)\b/.test(
  source.replace(/\/\/.*$/gm, '').replace(/agentColumn/g, '')), 'no U5 symbols');
assert.match(source, /onTabRequested: function \(direction\) \{ panel\.jumpCursor\(direction\) \}/);
assert.ok(!/^  Keys\.onPressed/m.test(source), 'no Keys.onPressed on the catcher');
assert.ok(/Accessible\.focused: panel\.cursorOnAgent\(/.test(source));
assert.ok(/Accessible\.focused: panel\.cursorOnSession\(row\.index\) && !panel\.agentAt/.test(source));
for (const n of ['Open session', 'Kill server', 'Delete session', 'Pin', 'Unpin'])
  assert.match(source, new RegExp(`["']${n}["']`), n);
assert.doesNotMatch(source, /hasCursor:/, 'no keyboard highlight on the row buttons (U5)');
assert.doesNotMatch(source, /Ctrl\+Shift\+=/, 'no ambiguous Ctrl+Shift+= next to Ctrl++');
assert.match(source, /forceLayout\(\)/, 'agent rows are laid out before their position is read');
assert.equal((source.match(/enabled: panel\.pinnable !== false/g) || []).length, 3);
assert.ok(/context: Qt\.WindowShortcut/.test(source));
assert.ok(/ConfirmOverlay \{/.test(source) && !/ConfirmDialog \{/.test(source));
assert.ok(/baseChrome \+ \(footer\.visible \? footer\.height/.test(source) && /var count = 2/.test(source));
assert.ok(/panel\.togglePin\(false\)/.test(source));
assert.ok(/n new · a ask · i stop · x end · \/ filter · \? keys/.test(source));
assert.ok(/o open · i stop · x end · \/ filter · \? keys/.test(source));
assert.ok(/text: panel\.emptyText\(\)/.test(source));
assert.match(source, /if \(hostBox\.visible\) \{ count \+= 1; height \+= hostBox\.height \}/);
// App config line (#34): its own box, independent of the error line, urgent,
// plain text, named for assistive tech, and counted in the chrome.
const configBox = source.match(/id: configBox[^]*?\n    \}/);
assert.ok(configBox, 'configBox exists');
assert.match(configBox[0], /visible: panel\.appConfigLine\(\) !== ""/);
assert.match(configBox[0], /text: panel\.appConfigLine\(\)/);
assert.match(configBox[0], /textFormat: Text\.PlainText/);
assert.match(configBox[0], /color: panel\.urgent/);
assert.match(configBox[0], /wrapMode: Text\.Wrap\s+maximumLineCount: 3/);
assert.match(configBox[0], /Accessible\.name: text/);
const staleBox = source.match(/id: staleBox[^]*?\n    \}\n/);
assert.match(staleBox[0], /wrapMode: Text\.Wrap\s+maximumLineCount: 3\s+elide: Text\.ElideRight/, 'the error line wraps in both surfaces');
assert.doesNotMatch(configBox[0], /errorLine/, 'not tied to the shared error line');
assert.match(source, /if \(configBox\.visible\) \{ count \+= 1; height \+= configBox\.height \}/);
assert.ok(source.indexOf('id: staleBox') < source.indexOf('id: configBox') &&
  source.indexOf('id: configBox') < source.indexOf('id: list'), 'under the error line, above the list');
// #39: the explanation block. Plain text, never clipped, under the title lines;
// the tint and the click area stay on the title lines.
{
  const row = source.slice(source.indexOf('id: agentRow'));
  const block = row.match(/Text \{\n\s+id: explainBlock\n[^]*?\n {16}\}/);
  assert.ok(block, 'explainBlock is inside agentRow');
  assert.match(block[0], /textFormat: Text\.PlainText/);
  assert.match(block[0], /wrapMode: Text\.Wrap/);
  assert.doesNotMatch(block[0], /maximumLineCount|elide/);
  assert.match(block[0], /visible: agentRow\.explained/);
  assert.match(block[0], /anchors\.topMargin: agentRow\.baseHeight/);
  assert.match(row, /readonly property bool explained: panel\.explainKey !== ""\n\s+&& panel\.agentKey\(row\.modelData, modelData\.pane\) === panel\.explainKey/);
  assert.match(row, /height: baseHeight \+ \(explained \? \(peeking \? peekBlock\.height : explainBlock\.implicitHeight\)/);
  assert.match(row, /Accessible\.description: !explained \? "" : peeking \? panel\.peekNote \+ "\\n" \+ panel\.explainText : panel\.explainText/);
  // #45: another program's text, so never markup; Esc closes a peek before anything else.
  const peek = row.match(/Item \{\n\s+id: peekBlock\n[^]*?\n {16}\}/);
  assert.equal(peek[0].match(/ Text \{/g).length, 2);
  assert.equal(peek[0].match(/textFormat: Text\.PlainText/g).length, 2);
  assert.match(source, /onCloseRequested: \{\n    if \(card\.closePeek\(\)\) return/);
  assert.match(source, /Key_Escape\) \{ if \(!card\.closePeek\(\)\) card\.clearFilter\(\) \}/);
  const mouse = row.match(/MouseArea \{\n\s+id: agentMouse\n[^]*?\n {16}\}/)[0];
  assert.match(mouse, /height: agentRow\.baseHeight/);
  assert.doesNotMatch(mouse, /anchors\.fill/);
  const shield = row.match(/MouseArea \{\n\s+id: explainMouse\n[^]*?\n {16}\}/);
  assert.ok(shield, 'the explanation has its own MouseArea');
  assert.match(shield[0], /anchors\.topMargin: agentRow\.baseHeight/);
  assert.match(shield[0], /visible: agentRow\.explained/);
  assert.match(shield[0], /hoverEnabled: true/);
  assert.match(shield[0], /cursorToAgent\(row\.index, agentRow\.index\)/);
  assert.doesNotMatch(shield[0], /openSession|focusAgent/);
  const tint = row.slice(row.indexOf('Rectangle {'), row.indexOf('color: agentRow.tintAlpha'));
  assert.match(tint, /height: agentRow\.baseHeight/);
  assert.doesNotMatch(tint, /anchors\.fill/);
}
// #45: the new keys are in both places a user looks.
{
  const readme = fs.readFileSync(`${__dirname}/../README.md`, 'utf8');
  const sheet = require('node:child_process').execFileSync('bash', [`${__dirname}/../bin/herdr-menu-keys`, '--print'], { encoding: 'utf8' });
  assert.match(readme, /^\| `v` \| .*last 40 lines/m);
  assert.match(readme, /`PageUp`, `PageDown` and the mouse wheel scroll/);
  assert.match(readme, /^\| `Esc` \| Close the output shown by `v`/m);
  assert.match(sheet, /^v +→ Last 40 lines/m);
  for (const [what, text] of [['README', readme.slice(readme.indexOf('### Filtering'))], ['sheet', sheet.slice(sheet.indexOf('Filter line'))]])
    assert.match(text, /^(\| `Esc` \| |ESCAPE +→ )Close the output shown by `?v`?, or clear the filter/m, `${what}: Esc in the filter line`);
  assert.match(sheet, /^PAGE UP {2}\/ {2}PAGE DOWN +→/m);
}
// the host page's keys are in the README and in the printed sheet (#46)
{
  const readme = fs.readFileSync(`${__dirname}/../README.md`, 'utf8').split('### Your hosts (after `m`)')[1].split('\n### ')[0];
  const sheet = require('node:child_process').execFileSync('bash', [`${__dirname}/../bin/herdr-menu-keys`, '--print'], { encoding: 'utf8' });
  const hosts = sheet.split('── Hosts (after m)')[1].split('\n── ')[0];
  for (const [k, sheetKey] of [['Enter', 'RETURN'], ['t', 't'], ['n', 'n'], ['x', 'x'], ['r', 'r'], ['Esc', 'ESCAPE']]) {
    assert.ok(readme.includes(`| \`${k}\` |`), `README: ${k}`);
    assert.ok(new RegExp(`^${sheetKey} +→ `, 'm').test(hosts), `sheet: ${sheetKey}`);
  }
  assert.match(sheet, /^m +→ /m);
}
console.log('ui-card ok');
