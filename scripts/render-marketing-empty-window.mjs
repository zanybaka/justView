#!/usr/bin/env node
/**
 * Marketing still: empty justView window (dark), 16:10.
 * Usage: node scripts/render-marketing-empty-window.mjs [out-png] [width=2240]
 */
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const sharp = require(
  process.env.SHARP_PATH ??
    join(dirname(fileURLToPath(import.meta.url)), '../../pohub-site/node_modules/sharp'),
);

const __dirname = dirname(fileURLToPath(import.meta.url));
const repo = join(__dirname, '..');
const outArg = process.argv[2] ?? join(repo, 'docs/images/window-empty-dark.png');
const outW = Number(process.argv[3] ?? 2240);
const outH = Math.round((outW * 10) / 16);
const version = process.env.MARKETING_VERSION ?? '0.1.0';
const build = process.env.BUILD_NUMBER ?? '10';
const title = `justView ${version} (${build})`;
const hint = 'Drop an image here, press ⌘O, or open a file from Finder.';

const titleBar = Math.round(outH * 0.052);
const radius = Math.round(outW * 0.014);
const dotR = Math.round(outW * 0.0065);
const dotY = Math.round(titleBar * 0.52);
const dotX0 = Math.round(outW * 0.028);
const dotGap = Math.round(outW * 0.016);

const menuH = Math.round(outH * 0.075);
const winX = Math.round(outW * 0.07);
const winY = menuH + Math.round(outH * 0.02);
const winW = Math.round(outW * 0.86);
const winH = outH - winY - Math.round(outH * 0.05);
const menuFont = Math.round(outW * 0.012);
const menuBold = Math.round(outW * 0.0125);

const svg = `<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="${outW}" height="${outH}" viewBox="0 0 ${outW} ${outH}">
  <defs>
    <filter id="shadow" x="-6%" y="-6%" width="112%" height="115%">
      <feDropShadow dx="0" dy="${Math.round(outH * 0.01)}" stdDeviation="${Math.round(outW * 0.008)}" flood-opacity="0.35"/>
    </filter>
  </defs>
  <rect width="100%" height="100%" fill="#1a1a1a"/>
  <text x="${Math.round(outW * 0.035)}" y="${Math.round(menuH * 0.62)}"
    font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    font-size="${menuFont}" fill="#f5f5f7" font-weight="600">&#63743;</text>
  <text x="${Math.round(outW * 0.058)}" y="${Math.round(menuH * 0.62)}"
    font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    font-size="${menuBold}" fill="#f5f5f7" font-weight="600">justView</text>
  <text x="${Math.round(outW * 0.14)}" y="${Math.round(menuH * 0.62)}"
    font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    font-size="${menuFont}" fill="#f5f5f7">File</text>
  <text x="${Math.round(outW * 0.175)}" y="${Math.round(menuH * 0.62)}"
    font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    font-size="${menuFont}" fill="#f5f5f7">View</text>
  <text x="${Math.round(outW * 0.215)}" y="${Math.round(menuH * 0.62)}"
    font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    font-size="${menuFont}" fill="#f5f5f7">Help</text>
  <text x="${Math.round(outW * 0.26)}" y="${Math.round(menuH * 0.62)}"
    font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    font-size="${menuFont}" fill="#f5f5f7">Window</text>
  <g filter="url(#shadow)">
    <rect x="${winX}" y="${winY}" width="${winW}" height="${winH}" rx="${radius}" fill="#282828"/>
    <rect x="${winX}" y="${winY}" width="${winW}" height="${titleBar}" rx="${radius}" fill="#303030"/>
    <rect x="${winX}" y="${winY + titleBar - radius}" width="${winW}" height="${radius}" fill="#303030"/>
    <circle cx="${winX + dotX0}" cy="${winY + dotY}" r="${dotR}" fill="#ff5f57"/>
    <circle cx="${winX + dotX0 + dotGap}" cy="${winY + dotY}" r="${dotR}" fill="#febc2e"/>
    <circle cx="${winX + dotX0 + dotGap * 2}" cy="${winY + dotY}" r="${dotR}" fill="#28c840"/>
    <text x="${winX + winW / 2}" y="${winY + Math.round(titleBar * 0.67)}" text-anchor="middle"
      font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
      font-size="${Math.round(outW * 0.013)}" fill="#e8e8e8" font-weight="500">${escapeXml(title)}</text>
    <text x="${winX + winW / 2}" y="${winY + winH * 0.52}" text-anchor="middle"
      font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
      font-size="${Math.round(outW * 0.014)}" fill="#98989d">
      <tspan x="${winX + winW / 2}" dy="0">${escapeXml(hintLine(hint, 0))}</tspan>
      <tspan x="${winX + winW / 2}" dy="${Math.round(outW * 0.021)}">${escapeXml(hintLine(hint, 1))}</tspan>
    </text>
  </g>
</svg>`;

function escapeXml(s) {
  return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;');
}

function hintLine(text, line) {
  if (line === 0) return 'Drop an image here, press ⌘O, or open a file';
  return 'from Finder.';
}

const png = await sharp(Buffer.from(svg)).png().toBuffer();
await sharp(png).toFile(outArg);
console.log(`Wrote ${outArg} (${outW}×${outH})`);