// Copyright (c) 2026 Kubai087. Licensed under the Kubai Icons License; see LICENSE.
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { sharp } from './static-dom.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const assets = fileURLToPath(new URL('../../../App/Assets.xcassets/', import.meta.url));
const preview = path.join(root, 'preview');
const checkDir = process.argv[2];
const { types } = JSON.parse(await fs.readFile(path.join(root, 'manifest.json'), 'utf8'));
const labels = {
  macos27: ['macOS 27', 'Golden Gate'],
  macos26: ['macOS 26', 'Tahoe'],
  macos15: ['macOS 15', 'Sequoia'],
  macos14: ['macOS 14', 'Sonoma'],
  macos13: ['macOS 13', 'Ventura'],
  macos12: ['macOS 12', 'Monterey'],
  macos: ['最新版本', 'macOS · IPSW'],
  linux: ['Linux', '通用'],
  ubuntu: ['Ubuntu 24.04', '长期支持版'],
  debian: ['Debian', '最新版'],
  fedora: ['Fedora', '最新版'],
  linuxDisk: ['空白磁盘', '从 ISO 安装'],
  ipswURL: ['IPSW 下载地址', '输入 URL'],
  ipswFile: ['本地 IPSW 文件', '从本机选择'],
  registry: ['镜像地址', '从仓库克隆'],
};
const themes = [
  { file: 'light', name: '浅色', background: '#F4F4F3', surface: '#EDEDEB', border: '#DADAD8', primary: '#1D1D1F', secondary: '#616166' },
  { file: 'dark', name: '深色', background: '#1F1F21', surface: '#272729', border: '#37373A', primary: '#F2F2F4', secondary: '#A8A8AD' },
];
const iconSizes = [24, 30, 48];
const columns = 5;
const cardWidth = 120;
const cardHeight = 92;
const gap = 8;
const margin = 16;
const names = Object.keys(types);
const width = columns * (cardWidth + gap) - gap + 2 * margin;
const height = Math.ceil(names.length / columns) * (cardHeight + gap) - gap + 2 * margin;

await fs.mkdir(preview, { recursive: true });
if (checkDir) await fs.mkdir(checkDir, { recursive: true });

for (const theme of themes) {
  const sources = await Promise.all(names.map(async (name) => {
    const set = path.join(assets, `SystemIcon-${name}.imageset`);
    const source = await fs.readFile(path.join(set, `${theme.file}.svg`));
    if (/<(?:script|text|image)\b|undefined|NaN|https?:\/\/(?!www\.w3\.org)/.test(source.toString())) {
      throw new Error(`系统图标 ${name} 的 ${theme.name} SVG 含无效或外部内容`);
    }
    return source;
  }));
  for (const size of iconSizes) {
    const iconCenterY = size === 48 ? 27 : 31;
    const rendered = await Promise.all(sources.map((source) =>
      sharp(source).resize(size * 2, size * 2).png().toBuffer()
    ));
    if (size !== 30 && !checkDir) continue;

    const cards = names.map((name, index) => {
      const x = margin + (index % columns) * (cardWidth + gap);
      const y = margin + Math.floor(index / columns) * (cardHeight + gap);
      const center = x + cardWidth / 2;
      const [title, subtitle] = labels[name];
      return `
        <rect x="${x}" y="${y}" width="${cardWidth}" height="${cardHeight}" rx="10"
          fill="${theme.surface}" stroke="${theme.border}" stroke-width=".5"/>
        <image x="${center - size / 2}" y="${y + iconCenterY - size / 2}" width="${size}" height="${size}"
          href="data:image/png;base64,${rendered[index].toString('base64')}"/>
        <text x="${center}" y="${y + 62}" fill="${theme.primary}" font-size="12" font-weight="500">${title}</text>
        <text x="${center}" y="${y + 76}" fill="${theme.secondary}" font-size="10">${subtitle}</text>`;
    }).join('');
    const sheet = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}">
      <rect width="100%" height="100%" fill="${theme.background}"/>
      <g text-anchor="middle" font-family="Helvetica Neue, PingFang SC, sans-serif">${cards}</g>
    </svg>`;
    const target = size === 30
      ? path.join(preview, `总览-${theme.name}.png`)
      : path.join(checkDir, `${size}pt-${theme.name}.png`);
    await sharp(Buffer.from(sheet), { density: 144 }).png().toFile(target);
  }
}
console.log(`已渲染 ${names.length} 个系统图标的浅色与深色预览，覆盖 ${iconSizes.join('、')}pt。`);
