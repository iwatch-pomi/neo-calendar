// ラボカレ アドオンストア。catalog.json と packs/<id>.json を読んで描く。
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

// 色を混ぜる（着せかえの見本。アプリの NeoColors.from と同じ割合）
function mix(bg, fg, t) {
  const p = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
  const a = p(bg);
  const b = p(fg);
  return `#${a.map((v, i) => Math.round(v + (b[i] - v) * t).toString(16).padStart(2, '0')).join('')}`;
}

const CORNER = { round: { label: 'まるい', scale: 1.45 }, normal: { label: 'ふつう', scale: 1 }, square: { label: 'かっちり', scale: 0.4 } };
const EVENTS = { fill: '塗り', outline: '枠線' };

// 着せかえの見本（アプリのホームを小さくしたもの）
function themeMock(t, big = false) {
  const scale = (CORNER[t.corner] || CORNER.normal).scale;
  const outline = t.events === 'outline';
  const style = [
    `--p:${t.primary}`,
    `--bg:${t.background}`,
    `--flex:${outline ? t.background : mix(t.background, t.primary, 0.09)}`,
    `--flex-border:${outline ? t.primary + '99' : 'transparent'}`,
    `--r:${scale}`,
  ].join(';');
  const event = (title, time, fixed) =>
    el(
      'div',
      { class: `mock-event ${fixed ? 'fixed' : 'flex'}` },
      el('span', { class: 'mock-dot' }),
      el('span', { class: 'mock-title', text: title }),
      el('span', { class: 'mock-time', text: time }),
    );
  return el(
    'div',
    { class: `mock${big ? ' big' : ''}`, style, 'aria-hidden': 'true' },
    el('div', { class: 'mock-head' }, el('span', { text: '12月1日(火)' }), el('span', { class: 'mock-pill', text: '+15分' })),
    event('研究室ミーティング', '9:30', true),
    event('レポート作成', '10:45', false),
    event('PCR 実験', '13:20', false),
  );
}

/** この端末で開くストア（Android なら Google Play、それ以外は App Store）。 */
function storeFor(catalog) {
  return isAndroid()
    ? { name: 'Google Play', url: catalog.googlePlayUrl }
    : { name: 'App Store', url: catalog.appStoreUrl };
}

function appStoreButton(catalog) {
  const store = storeFor(catalog);
  if (!store.url) {
    return el('span', { class: 'btn ghost', 'aria-disabled': 'true', text: `${store.name} で公開予定` });
  }
  return el('a', { class: 'btn ghost', href: store.url, rel: 'noopener', text: `${store.name} で入手` });
}

/** Web 版のラボカレの URL（末尾の / なし）。なければ空。 */
function webAppUrl(catalog) {
  return (catalog.webAppUrl || '').replace(/\/+$/, '');
}

/** PC などスマホ以外で、Web 版のラボカレに送るか。 */
function useWebApp(catalog) {
  return !isMobile() && webAppUrl(catalog) !== '';
}

/**
 * ラボカレで開くボタン。スマホはアプリ（neocalendar://）、PC は Web 版（?store=）を開く。
 * どちらも、アプリで確認のボタンを押すと使えるようになる。
 */
function openInApp(path, label, catalog) {
  if (useWebApp(catalog)) {
    const href = `${webAppUrl(catalog)}/?store=${encodeURIComponent(path)}`;
    const link = el('a', { class: 'btn', href, target: '_blank', rel: 'noopener', 'data-web-link': '' }, label);
    link.addEventListener('click', () => setTimeout(() => showSentNotice('web'), 300));
    return link;
  }
  const link = el('a', { class: 'btn', href: APP_SCHEME + path, 'data-app-link': '' }, label);
  // アプリに切り替わったことが分かるように、押したあとで次にすることを出す
  link.addEventListener('click', () => {
    if (isMobile()) setTimeout(() => showSentNotice('app'), 700);
  });
  return link;
}

function showSentNotice(target) {
  const web = target === 'web';
  if (document.querySelector('.sent-notice')) return;
  const close = el('button', { class: 'btn', type: 'button', text: 'OK' });
  const notice = el(
    'div',
    { class: 'sent-notice', role: 'dialog', 'aria-modal': 'true', 'aria-labelledby': 'sent-title' },
    el(
      'div',
      { class: 'sent-box' },
      el('div', { class: 'sent-check', 'aria-hidden': 'true', text: '✓' }),
      el('h2', { id: 'sent-title', text: web ? 'Web 版で開きました！' : 'ラボカレに送りました！' }),
      el('p', {
        text: web
          ? '新しく開いたタブに切り替えてください。'
          : isAndroid()
            ? 'ラボカレが開かないときは、アプリを開いてください。'
            : '左上の × を押してアプリに戻ってください。',
      }),
      el('p', {
        class: 'sent-sub',
        text: web
          ? '出ている確認のボタンを押すと、すぐに使えるようになります（サインインしていないときは、サインインのあとに出ます）。'
          : 'アプリに出ている確認のボタンを押すと、すぐに使えるようになります。',
      }),
      close,
    ),
  );
  const dismiss = () => notice.remove();
  close.addEventListener('click', dismiss);
  notice.addEventListener('click', (e) => { if (e.target === notice) dismiss(); });
  document.body.append(notice);
  close.focus();
}

function isAndroid() {
  return /Android/i.test(navigator.userAgent);
}

function isMobile() {
  // iPad の Safari は Mac と名乗るので、タッチできるかでも見分ける
  if (/Macintosh/i.test(navigator.userAgent) && navigator.maxTouchPoints > 1) return true;
  return /iPhone|iPad|iPod|Android/i.test(navigator.userAgent);
}

function appNote(catalog) {
  return el('p', {
    class: 'note',
    text: isMobile()
      ? 'ラボカレが入っていると、アプリが開いて追加の確認が出ます。'
      : useWebApp(catalog)
        ? 'Web 版のラボカレが開いて、追加の確認が出ます。スマホのアプリに追加するときは、スマホでこのページを開いてください。'
        : 'ラボカレを入れたスマホでこのページを開くと、アプリに追加できます。',
  });
}

function header(catalog) {
  const store = storeFor(catalog);
  const get = store.url
    ? el('a', { class: 'get', href: store.url, rel: 'noopener', text: 'アプリを入手' })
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
        el('img', { class: 'logo-mark', src: 'logo.png', alt: '' }),
        el('span', {}, 'ラボカレ', el('small', { text: 'アドオンストア' })),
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
      el('p', { text: '予定パックと着せかえは無料です。予定パックは「複数予定の一括登録」に、着せかえは「着せかえ」に追加されます。' }),
      el(
        'p',
        {},
        el('a', { class: 'policy-link', href: 'privacy.html', text: 'プライバシーポリシー' }),
        ' ・ ',
        el('a', { class: 'policy-link', href: 'terms.html', text: '利用規約' }),
      ),
      el('p', { text: '© ラボカレ' }),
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

function themeCard(theme) {
  return el(
    'a',
    { class: 'theme', href: `theme.html?id=${encodeURIComponent(theme.id)}`, 'data-theme': theme.id },
    themeMock(theme),
    el('div', { class: 'theme-name' }, el('span', { class: 'swatch', style: `background:${theme.primary}` }), theme.name),
  );
}

function iconCard(icon) {
  return el(
    'a',
    { class: 'icon', href: `${APP_SCHEME}icon/${icon.id}`, 'data-icon': icon.id },
    el('img', { src: icon.img, alt: '', width: 72, height: 72, loading: 'lazy' }),
    el('span', { text: icon.name }),
  );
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
          el('h1', {}, '研究室の毎日を、', el('br'), '自分の段取りに。'),
          el('p', {
            text: '実験・ゼミ・授業で埋まる毎日に。アドオンで機能を足して、予定パックで「いつもの段取り」をまとめて入れる。気に入ったものをラボカレに追加しましょう。',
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
      el('button', { class: 'tab', role: 'tab', 'aria-selected': 'false', 'data-target': 'themes', text: '着せかえ' }),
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
      el(
        'section',
        { id: 'themes' },
        el('div', { class: 'section-head' }, el('h2', { text: '着せかえ' }), el('span', { class: 'count', text: `${catalog.themes.length}個` })),
        el('p', { class: 'section-lead', text: 'カレンダーの色とデザインを変えます。追加すると、アドオン「着せかえ」で切り替えられます。' }),
        el('div', { class: 'themes' }, catalog.themes.map(themeCard)),
        el('h3', { class: 'sub-head', id: 'icons', text: 'アプリのアイコン' }),
        el('p', { class: 'section-lead', text: 'iPhone でタップすると、ホーム画面のアイコンを変えられます。' }),
        el('div', { class: 'icons' }, catalog.icons.map(iconCard)),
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
  const sections = ['addons', 'packs', 'themes'].map((id) => document.getElementById(id));
  window.addEventListener('scroll', () => {
    const current = sections.filter((s) => s.getBoundingClientRect().top < window.innerHeight * 0.5).pop();
    select((current || sections[0]).id);
  }, { passive: true });
  const target = { '#packs': 'packs', '#themes': 'themes', '#icons': 'icons' }[location.hash];
  if (target) {
    select(target === 'icons' ? 'themes' : target);
    requestAnimationFrame(() => document.getElementById(target).scrollIntoView());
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
  document.title = `${addon.name} | ラボカレ アドオンストア`;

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
      el('div', { class: 'actions' }, openInApp(`addon/${addon.id}`, 'ラボカレで追加', catalog), appStoreButton(catalog)),
      appNote(catalog),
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
  document.title = `${pack.name} | ラボカレ アドオンストア`;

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
      el('div', { class: 'actions' }, openInApp(`pack/${pack.id}`, 'ラボカレに追加', catalog), appStoreButton(catalog)),
      appNote(catalog),
      el('p', { class: 'note', text: '時刻は開始からの時間です。カレンダーに入れるときに開始の日時を選びます。' }),
    ),
  );
  root.append(footer());
}

function themedButton(button, color) {
  button.style.background = color;
  button.style.boxShadow = `0 8px 20px ${color}47`;
  return button;
}

async function renderTheme(root) {
  const catalog = await loadJson('catalog.json');
  document.body.prepend(header(catalog));
  const id = new URLSearchParams(location.search).get('id');
  const theme = catalog.themes.find((t) => t.id === id);
  if (!theme) return notFound(root, catalog, '着せかえが見つかりませんでした。');
  document.title = `${theme.name} | ラボカレ アドオンストア`;
  const icon = catalog.icons.find((i) => i.id === theme.id);

  root.append(
    el(
      'div',
      { class: 'wrap' },
      el('a', { class: 'back', href: './#themes', text: '‹ 着せかえ一覧へ' }),
      el('div', { class: 'detail-head' }, el('h1', { text: theme.name }), el('span', { class: 'badge free', text: '無料' })),
      el(
        'p',
        { class: 'detail-tagline' },
        `角：${(CORNER[theme.corner] || CORNER.normal).label}　予定：${EVENTS[theme.events] || EVENTS.fill}　`,
        theme.tags.map((t) => el('span', { class: 'badge tag', text: t, style: 'margin-right:4px' })),
      ),
      themeMock(theme, true),
      el('p', { class: 'desc', text: theme.description }),
      el('div', { class: 'actions' }, themedButton(openInApp(`theme/${theme.id}`, 'ラボカレで着せかえる', catalog), theme.primary), appStoreButton(catalog)),
      appNote(catalog),
      el('p', { class: 'note', text: 'アドオン「着せかえ」で、角の丸みや予定の見た目はあとから変えられます。' }),
      icon
        ? el(
            'div',
            { class: 'pair' },
            el('img', { src: icon.img, alt: '', width: 56, height: 56 }),
            el(
              'div',
              {},
              el('strong', { text: `アイコンもおそろいに` }),
              el('p', { class: 'note', text: isMobile() ? 'ホーム画面のアイコンを変えます。' : 'スマホのアプリで、ホーム画面のアイコンを変えられます。' }),
            ),
            isMobile()
              ? el('a', { class: 'btn ghost', href: `${APP_SCHEME}icon/${icon.id}`, text: 'アイコンを変える' })
              : el('span', { class: 'btn ghost', 'aria-disabled': 'true', text: 'スマホで変えられます' }),
          )
        : null,
    ),
  );
  root.append(footer());
}

const pages = { index: renderIndex, addon: renderAddon, pack: renderPack, theme: renderTheme };
const root = document.getElementById('app');
pages[document.body.dataset.page](root).catch((e) => {
  console.error(e);
  root.append(el('p', { class: 'empty', text: '読み込めませんでした。時間をおいてもう一度お試しください。' }));
});
