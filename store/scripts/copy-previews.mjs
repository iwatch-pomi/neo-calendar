// アプリのプレビュー画像（assets/addon_previews/*.webp）を store/public/img/ に、
// アプリのアイコン（assets/app_icons/*.png）を store/public/img/icons/ にコピーする。
// firebase deploy の前に自動で動く（firebase.json の hosting.predeploy）。
// 手で動かすとき：node store/scripts/copy-previews.mjs
import { copyFileSync, mkdirSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const from = join(root, 'assets', 'addon_previews');
const to = join(root, 'store', 'public', 'img');

mkdirSync(to, { recursive: true });
const files = readdirSync(from).filter((f) => f.endsWith('.webp'));
for (const f of files) copyFileSync(join(from, f), join(to, f));
console.log(`プレビュー画像を ${files.length} 枚コピーしました → store/public/img/`);

const iconsFrom = join(root, 'assets', 'app_icons');
const iconsTo = join(to, 'icons');
mkdirSync(iconsTo, { recursive: true });
const icons = readdirSync(iconsFrom).filter((f) => f.endsWith('.png'));
for (const f of icons) copyFileSync(join(iconsFrom, f), join(iconsTo, f));
console.log(`アイコンを ${icons.length} 個コピーしました → store/public/img/icons/`);
