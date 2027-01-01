// プライバシーポリシー（docs/privacy-policy.md）・利用規約（docs/terms.md）・
// アカウント削除の案内（docs/delete-account.md）を、ストアのページ（privacy.html など）にする。
// firebase deploy の前に自動で動く（firebase.json の hosting.predeploy）。
// 手で動かすとき：node store/scripts/build-privacy.mjs
//
// 元の文章は docs の .md だけ。ここで HTML を書き足さないこと。
// 使える書き方：見出し（# ## ###。末尾の {#id} でページ内リンクの行き先にできる）、
// リンクは https・mailto・ページ内（#id）・同じサイトのページ（privacy.html など）、段落、箇条書き（- ）、表、**太字**、[リンク](URL)、`コード`。
// 文中のメールアドレスと https の URL は、そのままリンクになる。
import { readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const pages = [
  {
    source: join(root, 'docs', 'privacy-policy.md'),
    target: join(root, 'store', 'public', 'privacy.html'),
    description: 'ラボカレ（LabCale）のプライバシーポリシー / Privacy Policy',
    done: 'プライバシーポリシーを作りました → store/public/privacy.html',
  },
  {
    source: join(root, 'docs', 'delete-account.md'),
    target: join(root, 'store', 'public', 'delete-account.html'),
    description: 'ラボカレ（LabCale）のアカウントとデータの削除 / Delete your account',
    done: 'アカウント削除の案内を作りました → store/public/delete-account.html',
  },
  {
    source: join(root, 'docs', 'terms.md'),
    target: join(root, 'store', 'public', 'terms.html'),
    description: 'ラボカレ（LabCale）の利用規約 / Terms of Use',
    done: '利用規約を作りました → store/public/terms.html',
  },
  {
    source: join(root, 'docs', 'tokushoho.md'),
    target: join(root, 'store', 'public', 'tokushoho.html'),
    description: 'ラボカレの特定商取引法に基づく表記',
    done: '特定商取引法に基づく表記を作りました → store/public/tokushoho.html',
    // 氏名などの【…】を書き込むまでは公開しない
    draft: /【[^】]*】/,
  },
];

const escape = (s) =>
  s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

/** 1行の中の書式（太字・リンク・コード・メールアドレス・URL）を HTML にする。 */
function inline(text) {
  const parts = [];
  const pattern =
    /\*\*(.+?)\*\*|\[([^\]]+)\]\((https?:\/\/[^)\s]+|mailto:[^)\s]+|#[\w-]+|[\w-]+\.html(?:#[\w-]+)?)\)|`([^`]+)`|(https?:\/\/[^\s）)、。]+)|([\w.+-]+@[\w-]+(?:\.[\w-]+)+)/g;
  let last = 0;
  for (const m of text.matchAll(pattern)) {
    parts.push(escape(text.slice(last, m.index)));
    const [, bold, label, href, code, url, email] = m;
    if (bold !== undefined) parts.push(`<strong>${inline(bold)}</strong>`);
    else if (label !== undefined) parts.push(link(href, escape(label)));
    else if (code !== undefined) parts.push(`<code>${escape(code)}</code>`);
    else if (url !== undefined) parts.push(link(url, escape(url)));
    else parts.push(link(`mailto:${email}`, escape(email)));
    last = m.index + m[0].length;
  }
  parts.push(escape(text.slice(last)));
  return parts.join('');
}

function link(href, label) {
  const external = href.startsWith('http');
  return `<a href="${escape(href)}"${external ? ' target="_blank" rel="noopener"' : ''}>${label}</a>`;
}

const cells = (row) =>
  row
    .trim()
    .replace(/^\||\|$/g, '')
    .split('|')
    .map((c) => c.trim());

/** Markdown を HTML にする（このポリシーで使う書き方だけ）。 */
function render(markdown) {
  const lines = markdown.replace(/\r\n/g, '\n').split('\n');
  const out = [];
  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    if (!line.trim()) {
      i++;
      continue;
    }
    const heading = /^(#{1,3})\s+(.*?)(?:\s+\{#([\w-]+)\})?$/.exec(line);
    if (heading) {
      const level = heading[1].length;
      const id = heading[3] ? ` id="${heading[3]}"` : '';
      out.push(`<h${level}${id}>${inline(heading[2])}</h${level}>`);
      i++;
      continue;
    }
    if (line.startsWith('|')) {
      const rows = [];
      while (i < lines.length && lines[i].startsWith('|')) rows.push(lines[i++]);
      const [head, , ...body] = rows;
      out.push(
        '<div class="table"><table>',
        `<thead><tr>${cells(head).map((c) => `<th>${inline(c)}</th>`).join('')}</tr></thead>`,
        '<tbody>',
        // スマホでは行を縦に並べるので、列の名前を data-label で持たせる
        ...body.map(
          (r) =>
            `<tr>${cells(r)
              .map((c, j) => `<td data-label="${escape(cells(head)[j] ?? '')}">${inline(c)}</td>`)
              .join('')}</tr>`,
        ),
        '</tbody></table></div>',
      );
      continue;
    }
    if (line.startsWith('- ')) {
      const items = [];
      while (i < lines.length && lines[i].startsWith('- ')) items.push(lines[i++].slice(2));
      out.push('<ul>', ...items.map((t) => `<li>${inline(t)}</li>`), '</ul>');
      continue;
    }
    // 段落：空行・見出し・表・箇条書きまでの行を、改行を残してつなぐ
    const para = [];
    while (i < lines.length && lines[i].trim() && !/^(#{1,3}\s|\||- )/.test(lines[i])) {
      para.push(inline(lines[i++].trim()));
    }
    out.push(`<p>${para.join('<br>')}</p>`);
  }
  return out.join('\n');
}

function page(markdown, description) {
  const title = (/^#\s+(.*)$/m.exec(markdown)?.[1] ?? 'ラボカレ').replace(/\s+\{#[\w-]+\}$/, '');
  return `<!doctype html>
<html lang="ja">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#18A783">
  <meta name="description" content="${escape(description)}">
  <link rel="icon" href="favicon.png">
  <title>${escape(title)}</title>
  <link rel="stylesheet" href="style.css">
</head>
<body>
  <!-- docs の .md から store/scripts/build-privacy.mjs で作ったページ。直接は編集しない -->
  <header class="top">
    <div class="wrap">
      <a class="logo" href="./"><img class="logo-mark" src="logo.png" alt=""><span>ラボカレ<small>アドオンストア</small></span></a>
      <span class="spacer"></span>
    </div>
  </header>
  <main class="wrap policy">
${render(markdown)}
  </main>
  <footer>
    <div class="wrap">
      <p><a href="./">アドオンストアへ戻る</a></p>
      <p>© ラボカレ</p>
    </div>
  </footer>
</body>
</html>
`;
}

let privacy = '';
for (const { source, target, description, done, draft } of pages) {
  // Windows のメモ帳で保存したときの BOM を外す
  const markdown = readFileSync(source, 'utf8').replace(/^\uFEFF/, '');
  if (draft?.test(markdown)) {
    rmSync(target, { force: true });
    console.log(`下書きのため公開しません：${source.slice(root.length + 1)}（【…】を書き込むと公開されます）`);
    continue;
  }
  writeFileSync(target, page(markdown, description));
  console.log(done);
  if (target.endsWith('privacy.html')) privacy = markdown;
}
if (privacy.includes('連絡先を記入')) {
  console.warn(
    '⚠ docs/privacy-policy.md の「お問い合わせ」に連絡先がまだありません。' +
      'App Store の審査と Google の審査で必要なので、書き足してからもう一度デプロイしてください。',
  );
}
