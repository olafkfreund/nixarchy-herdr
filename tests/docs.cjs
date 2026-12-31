// The documents and their pictures belong together: every local link and picture
// exists, no picture is left over, and the README names both keys (#56).
const assert = require('node:assert/strict');
const fs = require('node:fs');
const root = `${__dirname}/../`;
const read = (f) => fs.readFileSync(root + f, 'utf8');
const files = fs.readdirSync(`${root}assets`).map((f) => `assets/${f}`);
const prose = (f) => read(f).replace(/```[\s\S]*?```/g, '');
const slug = (h) => h.toLowerCase().replace(/[^\w\- ]/g, '').replace(/ /g, '-');
const headings = (f) => [...prose(f).matchAll(/^#+ (.+)$/gm)].map((m) => slug(m[1]));
let linked = '';

for (const doc of ['README.md', 'AGENTS.md']) {
  const text = prose(doc);
  const targets = [...text.matchAll(/\]\(([^)\s]+)\)/g), ...text.matchAll(/(?:src|srcset|href)="([^"]+)"/g)].map((m) => m[1]);
  assert.ok(targets.length > 0, `${doc}: links are found`);
  for (const t of targets.filter((x) => !/^https?:/.test(x))) {
    const [file, anchor] = t.split('#');
    if (file) assert.ok(fs.existsSync(root + file), `${doc}: ${t} exists`);
    if (anchor) assert.ok(headings(file || doc).includes(anchor), `${doc}: ${t} is a heading`);
    linked += `${file}\n`;
  }
  for (const [, alt] of text.matchAll(/!\[([^\]]*)\]/g)) assert.ok(alt.length > 20, `${doc}: a picture says what it shows: "${alt}"`);
  for (const [tag] of text.matchAll(/<img[^>]*>/g)) assert.match(tag, /alt="[^"]{5,}"/, `${doc}: ${tag}`);
}
const qml = fs.readdirSync(root).filter((f) => f.endsWith('.qml')).map(read).join('');
for (const f of files) assert.ok(linked.split('\n').includes(f) || qml.includes(f), `${f} is used`);

const readme = read('README.md');
const news = readme.split('## What\'s new')[1].split('\n## ')[0];
for (const v of ['2.0', '1.11', '1.10', '1.9', '1.8', '1.7']) assert.match(news, new RegExp(`^- \\*\\*${v.replace('.', '\\.')}\\*\\*`, 'm'), `What's new: ${v}`);
assert.equal(JSON.parse(read('manifest.json')).version.split('.').slice(0, 2).join('.'), '2.0', 'What\'s new covers this version');

// Each key beside the installation it belongs to, in the opening and in the table.
const intro = readme.split('\n## ')[0];
const table = readme.split('### Opening')[1].split('\n### ')[0];
for (const [name, part] of [['opening', intro], ['key table', table]]) {
  assert.match(part.replace(/\s+/g, ' '), /`SUPER \+ ALT \+ H`[^.|]{0,20}on nixarchy/, `${name}: nixarchy's key`);
  assert.match(part.replace(/\s+/g, ' '), /`SUPER \+ SHIFT \+ H`[^.|]{0,30}\[install steps\]/, `${name}: the key of the install steps`);
}

// The settings: every key and value the store knows, and the limits, for people and for agents.
const choices = eval(read('HerdrStore.qml').match(/settingChoices: (\(\{[^]*?\}\))/)[1]);
const section = readme.split('### Settings (after `,`)')[1].split('\n### ')[0].replace(/\s+/g, ' ');
const agents = read('AGENTS.md').split('\n').find((l) => l.startsWith('| Settings |'));
assert.deepEqual(Object.keys(choices), ['notify', 'refresh', 'motion']);
for (const [key, values] of Object.entries(choices)) for (const text of [section, agents]) {
  assert.ok(text.includes(`\`${key}\``), key);
  for (const v of values) assert.ok(text.includes(`\`${v}\``), `${key}: ${v}`);
}
assert.match(section, /this machine only/); assert.match(section, /need the widget in the bar/);
assert.match(agents, /needs the bar widget, this machine only/);
assert.match(readme, /^\| `,` \| Settings/m);
assert.match(read('bin/herdr-menu-keys'), /^, +→ Settings/m);
// Editing a host's config: the key, and what a person has to know before using it.
const hosts = readme.split('### Your hosts (after `m`)')[1].split('\n### ')[0];
assert.match(hosts, /^\| `e` \| Edit/m, 'README: e');
const sheet = require('node:child_process').execFileSync('bash', [`${root}bin/herdr-menu-keys`, '--print'], { encoding: 'utf8' });
assert.match(sheet.split('── Hosts (after m)')[1].split('\n── ')[0], /^e +→ Edit/m, 'the key sheet: e');
assert.match(read('AGENTS.md'), /`e` on a host in the menu/, 'AGENTS.md: e');
const editing = readme.split('### Editing a host\'s herdr config (after `e`)')[1].split('\n### ')[0].replace(/\s+/g, ' ');
for (const w of [/NixOS or Home Manager/, /\.bak-/, /herdr server reload-config/, /`flock`/, /access lists/i, /at the same moment/]) assert.match(editing, w);
console.log('docs ok');
