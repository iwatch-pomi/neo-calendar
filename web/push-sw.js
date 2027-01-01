// 予定の通知を受け取る Service Worker（画面を閉じていても、ブラウザが動かす）。
// 中身は Cloud Functions の web-push.ts が送る。通知のためだけに使い、ページの読み込みには関わらない。
'use strict';

// これ以上遅れて届いたら、「10分後に始まります」ではなく、予定の日時だけを出す
const LATE_MS = 90 * 1000;

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('push', (event) => {
  let m = {};
  try {
    m = event.data.json();
  } catch (_) {
    // 読めなくても、何か出さないとブラウザが「バックグラウンドで更新されました」と出す
  }
  const late = Date.now() - m.at > LATE_MS;
  event.waitUntil(
    self.registration.showNotification(m.title || 'ラボカレ', {
      body: (late ? m.lateBody : m.body) || '予定を確かめてください',
      icon: 'icons/Icon-192.png',
      badge: 'icons/badge-96.png',
      // 同じ予定の前の通知は置き換え、もう一度鳴らす
      tag: m.tag || 'labcale',
      renotify: true,
      timestamp: m.at || Date.now(),
      lang: 'ja',
      data: { day: m.day || '' },
    }),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const day = (event.notification.data && event.notification.data.day) || '';
  event.waitUntil(
    (async () => {
      const pages = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      const page = pages.find((p) => p.focused) || pages.find((p) => p.visibilityState === 'visible') || pages[0];
      if (page) {
        try {
          const shown = await page.focus();
          (shown || page).postMessage({ type: 'labcale-open-day', day });
          return;
        } catch (_) {
          // 前に出せないときは、新しく開く
        }
      }
      const url = new URL('./', self.location.href);
      if (day) url.searchParams.set('day', day);
      await self.clients.openWindow(url.href);
    })(),
  );
});
