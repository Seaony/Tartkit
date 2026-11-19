// Copyright (c) 2026 Kubai087. Licensed under the Kubai Icons License; see LICENSE.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRenderer } from './static-dom.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const assets = fileURLToPath(new URL('../../../App/Assets.xcassets/', import.meta.url));
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'manifest.json'), 'utf8'));
const render = createRenderer(root);
const args = process.argv.slice(2);
const only = args[0] === '--only' ? args[1]?.split(',') : undefined;
const names = only ?? Object.keys(manifest.types);
const contents = {
  images: [
    { filename: 'light.svg', idiom: 'universal' },
    { filename: 'dark.svg', idiom: 'universal', appearances: [{ appearance: 'luminosity', value: 'dark' }] },
  ],
  info: { author: 'xcode', version: 1 },
  properties: { 'preserves-vector-representation': true },
};
const exported = names.map((name) => {
  const accent = manifest.colors[manifest.types[name]];
  if (!accent) throw new Error(`没有给 ${name} 指定颜色`);
  const dark = '#' + accent.slice(1).match(/../g)
    .map((channel) => Math.round(parseInt(channel, 16) * 0.76 + 255 * 0.24).toString(16).padStart(2, '0'))
    .join('').toUpperCase();
  return { name, light: render(name, accent), dark: render(name, dark) };
});

for (const { name, light, dark } of exported) {
  const set = path.join(assets, `SystemIcon-${name}.imageset`);
  fs.mkdirSync(set, { recursive: true });
  fs.writeFileSync(path.join(set, 'light.svg'), light);
  fs.writeFileSync(path.join(set, 'dark.svg'), dark);
  fs.writeFileSync(path.join(set, 'Contents.json'), JSON.stringify(contents, null, 2) + '\n');
}
console.log(`已导出 ${exported.length} 个系统图像集，每组含浅色和深色 SVG。`);
