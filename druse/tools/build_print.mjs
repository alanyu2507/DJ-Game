// Prints the ink layer of the dial (stage/textures/print.png) from an SVG.
//   node tools/build_print.mjs <folder of @fontsource packages>
// Units are thousandths of the dial radius, y down, the same shape as panes() in build_textures.py.
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
const { chromium } = createRequire(import.meta.url)('playwright');

const fonts = process.argv[2];
const out = join(dirname(fileURLToPath(import.meta.url)), '../stage/textures/print.png');
const SIZE = 4096;
const SPAN = 1060;
const INK = '#15131c';
const LIME = '#cbea3e';
const ORANGE = '#ee7420';

const face = (family, pack, weight) => {
  const data = readFileSync(join(fonts, pack, 'package/files', `${pack}-latin-${weight}-normal.woff2`));
  return `@font-face{font-family:${family};font-weight:${weight};src:url(data:font/woff2;base64,${data.toString('base64')})}`;
};
const css = [face('Bodoni', 'bodoni-moda', 400), face('Bodoni', 'bodoni-moda', 500), face('Chakra', 'chakra-petch', 400),
  face('Chakra', 'chakra-petch', 500), face('Mono', 'jetbrains-mono', 500)].join('');

const s = [];
const line = (x1, y1, x2, y2, w = 1.2, o = 0.8, c = INK, extra = '') =>
  s.push(`<path d="M${x1} ${y1}L${x2} ${y2}" stroke="${c}" stroke-width="${w}" opacity="${o}" ${extra}/>`);
const rect = (x, y, w, h, c = INK, o = 1) => s.push(`<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="${c}" opacity="${o}"/>`);
// Small print stays readable on a 1080p screen: at least 19 units and dark ink.
const text = (x, y, size, str, { font = 'Mono', weight = 500, o = 0.85, anchor = 'start', gap = 0, c = INK, extra = '' } = {}) =>
  s.push(`<text x="${x}" y="${y}" font-family="${font}" font-weight="${weight}" font-size="${Math.max(size, 19)}" fill="${c}" opacity="${Math.max(o, 0.72)}" text-anchor="${anchor}" letter-spacing="${gap}" ${extra}>${str}</text>`);
const dot = (x, y, r = 4, c = INK, o = 1) => s.push(`<circle cx="${x}" cy="${y}" r="${r}" fill="${c}" opacity="${o}"/>`);
const ring = (x, y, r, w = 1, o = 0.5, extra = '') =>
  s.push(`<circle cx="${x}" cy="${y}" r="${r}" fill="none" stroke="${INK}" stroke-width="${w}" opacity="${o}" ${extra}/>`);
const cross = (x, y, r = 8, o = 0.85) => { line(x - r, y, x + r, y, 2, o); line(x, y - r, x, y + r, 2, o); };
const arc = (r, a, b, w, o = 1, c = INK, cx = 0, cy = 0) => {
  const p = (t) => `${cx + r * Math.cos(t * Math.PI / 180)} ${cy - r * Math.sin(t * Math.PI / 180)}`;
  s.push(`<path d="M${p(a)}A${r} ${r} 0 ${Math.abs(b - a) > 180 ? 1 : 0} ${b > a ? 0 : 1} ${p(b)}" fill="none" stroke="${c}" stroke-width="${w}" opacity="${o}"/>`);
};

// Top band: the next four bars
line(-335, -888, 335, -888, 1.4, 0.75);
dot(-96, -918, 6);
for (const [x, y, c] of [[-280, -888, '#e8dc6a'], [30, -888, '#a9dcea'], [-280, -776, '#e8dc6a']]) rect(x, y - 5, 44, 10, c);
s.push(`<path d="M-352 -888V-668H-300M-352 -790H-310" fill="none" stroke="${INK}" stroke-width="1.2" opacity=".55"/>`);
rect(-352, -672, 74, 10, INK, 0.55);
text(345, -884, 13, 'NEXT / 16 BARS', { gap: 1 });
ring(-96, -888, 58, 1, 0.35);
line(40, -866, 345, -866, 1, 0.35);
cross(-545, -614, 6, 0.5); cross(-240, -614, 6, 0.5); cross(505, -838, 6, 0.6);

// Left pane: a pressure-gauge ruler and the hatched reserve
for (let i = 0; i <= 62; i++) {
  const y = -470 + i * 22;
  const long = i % 5 === 0;
  if (y > -330 || i % 2 === 0) line(long ? -520 : -462 - (i % 5 === 2 ? 26 : 0), y, -432, y, long ? 2.6 : 1.4, long ? 0.85 : 0.6);
}
['60', '50', '40', '30', '20', '10'].forEach((n, i) => text(-552, -352 + i * 220, 27, n, { font: 'Bodoni', o: 0.75 }));
const hatch = [];
for (let i = -3; i < 16; i++) { const y = 200 + i * 84; hatch.push(`<path d="M-1000 ${y - 480}L-300 ${y + 220}" stroke="${INK}" stroke-width="33" opacity=".88"/>`); }
s.push(`<clipPath id="h"><path d="M-938 186H-452V850C-700 740 -880 500 -938 186Z"/></clipPath><g clip-path="url(#h)">${hatch.join('')}</g>`);
line(-940, 184, -450, 184, 5, 1);
text(-905, -158, 24, 'DENSITY', { font: 'Bodoni', weight: 500, gap: 1 });
text(-905, -132, 12, 'low / mid / high', { o: 0.6 });
['BASS', 'DRUM', 'KEYS', 'AIR'].forEach((n, i) => { text(-858, -84 + i * 26, 14, n, { o: 0.75 }); text(-782, -84 + i * 26, 14, ['1.0', '.72', '.40', '.08'][i], { o: 0.6 }); });
dot(-700, 90, 6, '#ffe9a0'); dot(-640, 150, 4); dot(-676, 178, 4);
cross(-700, -630); cross(-452, -470, 8, 0.6); cross(-440, 860, 9, 0.6);
arc(972, 203, 238, 1.2, 0.4);

// Main pane
cross(-398, -536); cross(34, -768, 7, 0.6); cross(-352, 236, 7, 0.7); cross(930, 246, 8, 0.7);
for (const [x, y] of [[145, -704], [205, -704], [460, -758], [460, -198]]) dot(x, y, 4.5);
for (const [x, y, r] of [[660, -676, 9], [742, -478, 14], [660, -280, 9]]) dot(x, y, r, INK, 0.75);
rect(20, -608, 30, 5); rect(20, -597, 30, 13, INK, 0.75);
line(-216, -372, -194, -372, 2, 0.7); line(-216, -208, -194, -208, 2, 0.7); line(-216, -200, -194, -200, 2, 0.7);
rect(216, -374, 4, 20, INK, 0.7); rect(226, -374, 4, 20, INK, 0.7);
s.push(`<rect x="24" y="-376" width="22" height="330" rx="11" fill="none" stroke="${INK}" stroke-width="1.4" opacity=".45"/>`);
cross(74, -10, 6, 0.6);
text(-200, 70, 46, 'IN THE MIX', { font: 'Chakra', o: 0.9 });
rect(50, 36, 690, 12); rect(50, 48, 170, 18);
text(238, 66, 15, 'BAR 33');
for (const x of [860, 895, 915]) dot(x, 48, x === 860 ? 5 : 3, INK, x === 860 ? 1 : 0.35);
line(-200, 122, 940, 122, 1, 0.3);
ring(292, 184, 40, 1.6, 0.55); rect(224, 238, 136, 12);
s.push(`<rect x="222" y="122" width="140" height="112" fill="none" stroke="${INK}" stroke-width="1" opacity=".3"/>`);
[['DECK A', '124.0', '8A', '+0.0'], ['DECK B', '126.0', '9A', '-1.6']].forEach(([n, ...v], i) => {
  const x = 380 + i * 290;
  text(x, 142, 14, n, { o: 0.7 }); line(x, 150, x + 250, 150, 1, 0.3);
  ['tempo', 'key', 'pitch'].forEach((k, j) => { text(x, 174 + j * 26, 13, k, { o: 0.45 }); text(x + 250, 174 + j * 26, 13, v[j], { o: 0.7, anchor: 'end' }); });
});
// Lens ring scale
for (let a = 100; a <= 260; a += 8) { const r = a * Math.PI / 180; const k = a % 40 === 20 ? 26 : 14; line(470 + 196 * Math.cos(r), -485 - 196 * Math.sin(r), 470 + (196 - k) * Math.cos(r), -485 - (196 - k) * Math.sin(r), 1.6, 0.55); }
arc(158, 95, 265, 1.2, 0.4, INK, 470, -485);
arc(178, 238, 306, 13, 1, INK, 470, -485); arc(150, -40, 20, 4, 0.8, INK, 470, -485);

// Title pane
s.push(`<path d="M-248 282H8L-22 318H-218Z" fill="${ORANGE}"/>`);
text(-352, 454, 132, 'DRUSE', { font: 'Bodoni', weight: 500, o: 1, gap: 2 });
text(-350, 500, 27, 'Side A', { font: 'Bodoni', weight: 500 }); text(218, 500, 27, 'No. 01', { font: 'Bodoni', weight: 500, anchor: 'end' });
line(250, 374, 655, 374, 3.2, 1); rect(8, 526, 647, 9);
line(-352, 530, 8, 530, 1, 0.4); line(8, 535, 8, 880, 1.2, 0.5);
s.push(`<rect x="272" y="418" width="360" height="66" rx="33" fill="none" stroke="${INK}" stroke-width="1.4" opacity=".4"/>`);
line(305, 451, 500, 451, 1, 0.35); dot(566, 451, 5);
[['crystal', 'amethyst'], ['growth', 'four stems'], ['tempo', '124 bpm'], ['key', '8A'], ['length', '3:12']].forEach(([a, b], i) => {
  text(-350, 562 + i * 30, 15, a, { o: 0.7 }); text(-8, 562 + i * 30, 15, b, { o: 0.45, anchor: 'end' }); });
[['wheel', 'opens the glass'], ['slider', 'amount heard'], ['knob', 'low / mid / high']].forEach(([a, b], i) => {
  text(26, 576 + i * 30, 15, a, { o: 0.75 }); text(112, 576 + i * 30, 15, b, { o: 0.45 }); });
line(470, 560, 470, 756, 4, 0.9, INK, 'stroke-dasharray="58 34 40 34 8 200"');
cross(-350, 334, 7, 0.4); cross(66, 334, 7, 0.4); cross(884, 334, 8, 0.6);
for (const [x, y] of [[240, 340], [262, 340], [745, 340], [585, 708], [618, 742]]) dot(x, y, 4.5);
for (const x of [-96, -60, -46, -34]) dot(x, 868, x === -96 ? 5 : 4);
arc(962, 263, 304, 1.3, 0.55); arc(962, 257.4, 263.4, 24, 1);
line(690, 600, 850, 380, 1.2, 0.3); line(230, 918, 226, 944, 2, 0.6);

const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${SIZE}" height="${SIZE}" viewBox="${-SPAN} ${-SPAN} ${2 * SPAN} ${2 * SPAN}">
<path d="M372 868L612 725" stroke="${LIME}" stroke-width="34"/>${s.join('')}</svg>`;
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: SIZE, height: SIZE } });
await page.setContent(`<style>${css}body{margin:0;background:transparent}svg{display:block}</style>${svg}`);
await page.evaluate(() => document.fonts.ready);
await page.screenshot({ path: out, omitBackground: true });
await browser.close();
