// Prints the fixed ink of the playable dial (play/dial/print.png) from an SVG.
//   node tools/build_play_print.mjs
// Units are thousandths of the dial radius, y down. The right half mirrors the left.
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
const { chromium } = createRequire(import.meta.url)('playwright');

const out = join(dirname(fileURLToPath(import.meta.url)), '../play/dial/print.png');
const SIZE = 4096;
const SPAN = 1060;
const INK = '#15131c';

const s = [];
const line = (x1, y1, x2, y2, w = 1.6, o = 0.7) => s.push(`<path d="M${x1} ${y1}L${x2} ${y2}" stroke="${INK}" stroke-width="${w}" opacity="${o}"/>`);
const dot = (x, y, r = 4, o = 0.8) => s.push(`<circle cx="${x}" cy="${y}" r="${r}" fill="${INK}" opacity="${o}"/>`);
const cross = (x, y, r = 8, o = 0.6) => { line(x - r, y, x + r, y, 2, o); line(x, y - r, x, y + r, 2, o); };
const rim = (side, at, r) => { const a = (35 + 110 * at) * Math.PI / 180; return [side * Math.sin(a) * r, Math.cos(a) * r]; };

for (const side of [-1, 1]) {
  // The rim scale: a long tick where one stem ends and the next begins
  for (let i = 0; i <= 40; i++) {
    const long = i % 10 === 0;
    line(...rim(side, i / 40, 966), ...rim(side, i / 40, long ? 945 : 955), long ? 3.4 : 1.6, long ? 0.9 : 0.55);
  }
  // Quiet rays between the stems
  for (let i = 0; i <= 4; i++) {
    for (let r = 330; r < 820; r += 44) line(...rim(side, i / 4, r), ...rim(side, i / 4, r + 12), 1.6, 0.35);
  }
  cross(side * 250, -330); cross(side * 250, 330);
  dot(side * 520, -905, 4.5); dot(side * 545, -890, 4.5, 0.5);
  dot(side * 520, 905, 4.5); dot(side * 545, 890, 4.5, 0.5);
}
// Top plate
line(-300, -612, 300, -612, 1.4, 0.45);
s.push(`<path d="M-150 -935H150L118 -905H-118Z" fill="${INK}"/>`);
cross(-404, -650, 7); cross(404, -650, 7);
// Bottom plate: hatching below the readout
s.push('<clipPath id="h"><path d="M-430 838H430L330 960H-330Z"/></clipPath><clipPath id="c"><circle r="968"/></clipPath><g clip-path="url(#c)"><g clip-path="url(#h)">');
for (let i = -12; i < 12; i++) line(i * 62, 820, i * 62 + 200, 1020, 27, 0.88);
s.push('</g></g>');
cross(-404, 650, 7); cross(404, 650, 7);

const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${SIZE}" height="${SIZE}" viewBox="${-SPAN} ${-SPAN} ${2 * SPAN} ${2 * SPAN}" fill="none">${s.join('')}</svg>`;
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: SIZE, height: SIZE } });
await page.setContent(`<style>body{margin:0;background:transparent}svg{display:block}</style>${svg}`);
await page.screenshot({ path: out, omitBackground: true });
await browser.close();
