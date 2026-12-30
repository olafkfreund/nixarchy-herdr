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
for (const v of ['1.10', '1.9', '1.8', '1.7']) assert.match(news, new RegExp(`^- \\*\\*${v.replace('.', '\\.')}\\*\\*`, 'm'), `What's new: ${v}`);
assert.equal(JSON.parse(read('manifest.json')).version.split('.').slice(0, 2).join('.'), '1.10', 'What\'s new covers this version');

// Each key beside the installation it belongs to, in the opening and in the table.
const intro = readme.split('\n## ')[0];
const table = readme.split('### Opening')[1].split('\n### ')[0];
for (const [name, part] of [['opening', intro], ['key table', table]]) {
  assert.match(part.replace(/\s+/g, ' '), /`SUPER \+ ALT \+ H`[^.|]{0,20}on nixarchy/, `${name}: nixarchy's key`);
  assert.match(part.replace(/\s+/g, ' '), /`SUPER \+ SHIFT \+ H`[^.|]{0,30}\[install steps\]/, `${name}: the key of the install steps`);
}
console.log('docs ok');
