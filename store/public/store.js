// NeoCalendar アドオンストア。catalog.json と packs/<id>.json を読んで描く。
// ビルド不要。文字はすべて textContent で入れる（HTML として解釈しない）。

const APP_SCHEME = 'neocalendar://';

async function loadJson(path) {
  const res = await fetch(path, { cache: 'no-cache' });
  if (!res.ok) throw new Error(`${path}: ${res.status}`);
  return res.json();
}

function el(tag, attrs = {}, ...children) {
  const node = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (v === undefined || v === null || v === false) continue;
    if (k === 'class') node.className = v;
    else if (k === 'text') node.textContent = v;
    else node.setAttribute(k, v === true ? '' : String(v));
  }
  for (const c of children.flat()) {
    if (c === null || c === undefined || c === false) continue;
    node.append(c instanceof Node ? c : document.createTextNode(String(c)));
  }
  return node;
}

function formatDuration(min) {
  const h = Math.floor(min / 60);
  const m = min % 60;
  if (h === 0) return `${m}分`;
  if (m === 0) return `${h}時間`;
  return `${h}時間${m}分`;
}

function formatOffset(min) {
  // パックの開始を 0:00 として「+1:20」のように見せる
  const h = Math.floor(min / 60);
  const m = String(min % 60).padStart(2, '0');
  return `+${h}:${m}`;
}

function priceBadge(addon) {
  return addon.paid
    ? el('span', { class: 'badge paid', text: '有料（アプリ内で購入）' })
    : el('span', { class: 'badge free', text: '無料' });
}

function strip(items) {
  const box = el('div', { class: 'strip', 'aria-hidden': 'true' });
  if (!items.length) return box;
  const first = Math.min(...items.map((i) => i.offsetMin));
  const last = Math.max(...items.map((i) => i.offsetMin + i.durationMin));
  const span = Math.max(1, last - first);
  for (const i of items) {
    const left = ((i.offsetMin - first) / span) * 100;
    const width = Math.max(1.5, (i.durationMin / span) * 100 - 0.8);
    box.append(
      el('span', {
        class: i.kind === 'fixed' ? 'fixed' : 'flex',
        style: `left:${left}%;width:${width}%`,
      }),
    );
  }
  return box;
}

function appStoreButton(catalog) {
  if (!catalog.appStoreUrl) {
    return el('span', { class: 'btn ghost', 'aria-disabled': 'true', text: 'App Store で公開予定' });
  }
  return el('a', { class: 'btn ghost', href: catalog.appStoreUrl, rel: 'noopener', text: 'App Store で入手' });
}

function openInApp(path, label) {
  return el('a', { class: 'btn', href: APP_SCHEME + path, 'data-app-link': '' }, label);
}

function isMobile() {
  return /iPhone|iPad|iPod|Android/i.test(navigator.userAgent);
}

function appNote() {
  return el('p', {
    class: 'note',
    text: isMobile()
      ? 'NeoCalendar が入っていると、アプリが開いて追加の確認が出ます。'
      : 'NeoCalendar を入れた iPhone でこのページを開くと、アプリに追加できます。',
  });
}

function header(catalog) {
  const get = catalog.appStoreUrl
    ? el('a', { class: 'get', href: catalog.appStoreUrl, rel: 'noopener', text: 'アプリを入手' })
    : null;
  return el(
    'header',
    { class: 'top' },
    el(
      'div',
      { class: 'wrap' },
      el(
        'a',
        { class: 'logo', href: './' },
        el('span', { class: 'logo-mark', text: 'N' }),
        el('span', {}, 'NeoCalendar', el('small', { text: 'アドオンストア' })),
      ),
      el('span', { class: 'spacer' }),
      get,
    ),
  );
}

function footer() {
  return el(
    'footer',
    {},
    el(
      'div',
      { class: 'wrap' },
      el('p', { text: '有料のアドオンは、アプリの中のプランで使えるようになります。このサイトでは購入できません。' }),
      el('p', { text: '予定パックは無料です。アプリの「複数予定の一括登録」に追加されます。' }),
      el('p', { text: '© NeoCalendar' }),
    ),
  );
}

function addonCard(addon) {
  const first = addon.previews[0];
  const shots = first ? el('img', { src: first.img, alt: first.caption, loading: 'lazy' }) : null;
  return el(
    'a',
    { class: 'card', href: `addon.html?id=${encodeURIComponent(addon.id)}`, 'data-addon': addon.id },
    el('div', { class: 'card-shot' }, shots),
    el(
      'div',
      { class: 'card-body' },
      el('div', { class: 'card-title' }, addon.name),
      el('div', { class: 'card-tagline', text: addon.tagline }),
      el('div', {}, priceBadge(addon)),
    ),
  );
}

function packCard(pack) {
  const box = el('div', { class: 'strip', 'aria-hidden': 'true' });
  const card = el(
    'a',
    { class: 'pack', href: `pack.html?id=${encodeURIComponent(pack.id)}`, 'data-pack': pack.id },
    el('div', { class: 'pack-name', text: pack.name }),
    box,
    el(
      'div',
      { class: 'pack-meta' },
      `${pack.itemCount}件 · ${formatDuration(pack.spanMin)}`,
      pack.tags.map((t) => el('span', { class: 'badge tag', text: t })),
    ),
  );
  loadJson(`packs/${encodeURIComponent(pack.id)}.json`)
    .then((data) => box.replaceWith(strip(data.items)))
    .catch(() => {});
  return card;
}

async function renderIndex(root) {
  const catalog = await loadJson('catalog.json');
  document.body.prepend(header(catalog));

  const heroShots = [['ai_assistant', 0], ['plan_pack', 1]]
    .map(([id, i]) => catalog.addons.find((a) => a.id === id)?.previews[i])
    .filter(Boolean)
    .map((p) => el('img', { src: p.img, alt: '' }));

  root.append(
    el(
      'div',
      { class: 'hero' },
      el(
        'div',
        { class: 'wrap' },
        el(
          'div',
          { class: 'hero-text' },
          el('h1', {}, 'カレンダーを、', el('br'), '自分の使い方に。'),
          el('p', {
            text: 'アドオンで機能を足して、予定パックで「いつもの段取り」をまとめて入れる。気に入ったものを NeoCalendar に追加しましょう。',
          }),
        ),
        el('div', { class: 'hero-shots' }, heroShots),
      ),
    ),
  );

  const tabs = el(
    'div',
    { class: 'wrap' },
    el(
      'nav',
      { class: 'tabs', role: 'tablist' },
      el('button', { class: 'tab', role: 'tab', 'aria-selected': 'true', 'data-target': 'addons', text: 'アドオン' }),
      el('button', { class: 'tab', role: 'tab', 'aria-selected': 'false', 'data-target': 'packs', text: '予定パック' }),
    ),
  );
  root.append(tabs);

  root.append(
    el(
      'div',
      { class: 'wrap' },
      el(
        'section',
        { id: 'addons' },
        el('div', { class: 'section-head' }, el('h2', { text: 'アドオン' }), el('span', { class: 'count', text: `${catalog.addons.length}個` })),
        el('p', { class: 'section-lead', text: 'アプリの中でオンにすると使えます。新しいアドオンは、アプリのアップデートで届きます。' }),
        el('div', { class: 'grid' }, catalog.addons.map(addonCard)),
      ),
      el(
        'section',
        { id: 'packs' },
        el('div', { class: 'section-head' }, el('h2', { text: '予定パック' }), el('span', { class: 'count', text: `${catalog.packs.length}個` })),
        el('p', { class: 'section-lead', text: 'いくつもの予定をセットにしたもの。追加すると、開始時刻を選ぶだけでまとめてカレンダーに入れられます。' }),
        el('div', { class: 'packs' }, catalog.packs.map(packCard)),
      ),
    ),
  );
  root.append(footer());

  // タブ：押すとその場所へ。スクロールに合わせて選ばれているタブも変える。
  const buttons = [...tabs.querySelectorAll('.tab')];
  const select = (id) => buttons.forEach((b) => b.setAttribute('aria-selected', String(b.dataset.target === id)));
  buttons.forEach((b) =>
    b.addEventListener('click', () => {
      select(b.dataset.target);
      document.getElementById(b.dataset.target).scrollIntoView({ behavior: 'smooth' });
    }),
  );
  const packsSection = document.getElementById('packs');
  window.addEventListener('scroll', () => {
    const top = packsSection.getBoundingClientRect().top;
    select(top < window.innerHeight * 0.5 ? 'packs' : 'addons');
  }, { passive: true });
  if (location.hash === '#packs') {
    select('packs');
    requestAnimationFrame(() => packsSection.scrollIntoView());
  }
}

function notFound(root, catalog, message) {
  root.append(
    el(
      'div',
      { class: 'wrap' },
      el('a', { class: 'back', href: './', text: '‹ ストアへ戻る' }),
      el('p', { class: 'empty', text: message }),
    ),
  );
  root.append(footer());
}

async function renderAddon(root) {
  const catalog = await loadJson('catalog.json');
  document.body.prepend(header(catalog));
  const id = new URLSearchParams(location.search).get('id');
  const addon = catalog.addons.find((a) => a.id === id);
  if (!addon) return notFound(root, catalog, 'アドオンが見つかりませんでした。');
  document.title = `${addon.name} | NeoCalendar アドオンストア`;

  root.append(
    el(
      'div',
      { class: 'wrap' },
      el('a', { class: 'back', href: './', text: '‹ ストアへ戻る' }),
      el('div', { class: 'detail-head' }, el('h1', { text: addon.name }), priceBadge(addon)),
      el('p', { class: 'detail-tagline', text: addon.tagline }),
      el(
        'div',
        { class: 'shots' },
        addon.previews.map((p) =>
          el('figure', { class: 'shot', style: 'margin:0' }, el('img', { src: p.img, alt: p.caption }), el('p', { text: p.caption })),
        ),
      ),
      el('p', { class: 'desc', text: addon.description }),
      el('div', { class: 'actions' }, openInApp(`addon/${addon.id}`, 'NeoCalendarで追加'), appStoreButton(catalog)),
      appNote(),
      addon.paid
        ? el('p', { class: 'note', text: '有料のアドオンです。アプリでオンにしたあと、アプリの中でプランを選んで使えます。' })
        : null,
    ),
  );
  root.append(footer());
}

async function renderPack(root) {
  const catalog = await loadJson('catalog.json');
  document.body.prepend(header(catalog));
  const id = new URLSearchParams(location.search).get('id');
  const pack = catalog.packs.find((p) => p.id === id);
  if (!pack) return notFound(root, catalog, '予定パックが見つかりませんでした。');
  document.title = `${pack.name} | NeoCalendar アドオンストア`;

  let data;
  try {
    data = await loadJson(`packs/${encodeURIComponent(pack.id)}.json`);
  } catch {
    return notFound(root, catalog, '予定パックを読み込めませんでした。');
  }
  const items = [...data.items].sort((a, b) => a.offsetMin - b.offsetMin);

  root.append(
    el(
      'div',
      { class: 'wrap' },
      el('a', { class: 'back', href: './#packs', text: '‹ 予定パック一覧へ' }),
      el('div', { class: 'detail-head' }, el('h1', { text: pack.name }), el('span', { class: 'badge free', text: '無料' })),
      el(
        'p',
        { class: 'detail-tagline' },
        `${items.length}件 · ${formatDuration(pack.spanMin)}　`,
        pack.tags.map((t) => el('span', { class: 'badge tag', text: t, style: 'margin-right:4px' })),
      ),
      strip(items),
      el(
        'ul',
        { class: 'items' },
        items.map((i) =>
          el(
            'li',
            {},
            el('span', { class: 'time', text: `${formatOffset(i.offsetMin)}〜 ${i.durationMin}分` }),
            el('span', { class: `dot ${i.kind === 'fixed' ? 'fixed' : 'flex'}` }),
            el('span', { text: i.title }),
            el('span', { class: 'kind', text: i.kind === 'fixed' ? 'ずらせない' : 'ずらせる' }),
          ),
        ),
      ),
      el(
        'div',
        { class: 'legend' },
        el('span', {}, el('span', { class: 'dot flex', style: 'display:inline-block;width:10px;height:10px;border-radius:3px;background:var(--flex)' }), 'ずらせる予定'),
        el('span', {}, el('span', { class: 'dot fixed', style: 'display:inline-block;width:10px;height:10px;border-radius:3px;background:var(--fixed)' }), 'ずらせない予定'),
      ),
      el('p', { class: 'desc', text: pack.description }),
      el('div', { class: 'actions' }, openInApp(`pack/${pack.id}`, 'NeoCalendarに追加'), appStoreButton(catalog)),
      appNote(),
      el('p', { class: 'note', text: '時刻は開始からの時間です。カレンダーに入れるときに開始の日時を選びます。' }),
    ),
  );
  root.append(footer());
}

const pages = { index: renderIndex, addon: renderAddon, pack: renderPack };
const root = document.getElementById('app');
pages[document.body.dataset.page](root).catch((e) => {
  console.error(e);
  root.append(el('p', { class: 'empty', text: '読み込めませんでした。時間をおいてもう一度お試しください。' }));
});
