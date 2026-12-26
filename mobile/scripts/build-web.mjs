import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const mobileRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const appRoot = resolve(mobileRoot, '..');
const output = resolve(mobileRoot, 'www');
const assets = [
  'index.html', 'household.html', 'app.js', 'household.mjs', 'household-core.mjs',
  'styles.css', 'collapsible.js', 'pricing.js', 'pdf-font.js',
  'icon-192.png', 'icon-512.png', 'icon-maskable-512.png'
];

rmSync(output, { recursive: true, force: true });
mkdirSync(output, { recursive: true });
for (const asset of assets) cpSync(resolve(appRoot, asset), resolve(output, asset));

// Packaged web assets live at capacitor://localhost and must use relative URLs.
for (const page of ['index.html', 'household.html']) {
  const file = resolve(output, page);
  let html = readFileSync(file, 'utf8');
  html = html.replace(/(\b(?:href|src)=["'])\/(?!\/)/g, '$1./');
  html = html.replace(/<script\s+src=["']\.\/pwa\.js[^"']*["'][^>]*><\/script>/g, '');
  html = html.replace(/<link\s+rel=["']manifest["'][^>]*>/g, '');
  if (html.includes('src="./pwa.js')) throw new Error('Service worker still included in native bundle');
  writeFileSync(file, html);
}

console.log(`Prepared ${assets.length} app assets in ${output}`);
