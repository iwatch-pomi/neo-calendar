// Web 版の予定の通知：ブラウザの許可と、宛先（PushSubscription）の登録。アプリの web_push_browser_web.dart から呼ぶ。
(function () {
  'use strict';
  // アプリのページとは別の範囲にする（ページの読み込みに関わらないように）
  var SCOPE = 'push/';

  function supported() {
    return 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
  }

  function bytes(base64url) {
    var s = atob(base64url.replace(/-/g, '+').replace(/_/g, '/'));
    return Uint8Array.from(s, function (c) { return c.charCodeAt(0); });
  }

  function same(buffer, key) {
    if (!buffer) return false;
    var a = new Uint8Array(buffer);
    return a.length === key.length && a.every(function (x, i) { return x === key[i]; });
  }

  /** 使えるようになるまで待つ（serviceWorker.ready は、このページを受け持つものしか待てない） */
  function activated(reg) {
    if (reg.active) return Promise.resolve(reg);
    var worker = reg.installing || reg.waiting;
    return new Promise(function (resolve, reject) {
      worker.addEventListener('statechange', function () {
        if (worker.state === 'activated') resolve(reg);
        if (worker.state === 'redundant') reject(new Error('service worker'));
      });
    });
  }

  async function current() {
    if (!supported()) return null;
    var reg = await navigator.serviceWorker.getRegistration(SCOPE);
    return reg && reg.scope.endsWith('/' + SCOPE) ? reg.pushManager.getSubscription() : null;
  }

  window.labcalePush = {
    supported: supported,
    permission: function () { return supported() ? Notification.permission : 'denied'; },
    request: function () { return Notification.requestPermission(); },
    timeZone: function () { return Intl.DateTimeFormat().resolvedOptions().timeZone || ''; },

    /** この端末の宛先を作り（あれば使い）、JSON で返す */
    subscribe: async function (publicKey) {
      var key = bytes(publicKey);
      var reg = await activated(await navigator.serviceWorker.register('push-sw.js', { scope: SCOPE }));
      var sub = await reg.pushManager.getSubscription();
      if (sub && !same(sub.options.applicationServerKey, key)) {
        await sub.unsubscribe();
        sub = null;
      }
      sub = sub || await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key });
      return JSON.stringify(sub);
    },

    /** 宛先をやめて、やめた宛先を返す（なければ空） */
    unsubscribe: async function () {
      var sub = await current();
      if (!sub) return '';
      await sub.unsubscribe();
      return sub.endpoint;
    },

    /** 通知を押したとき（このページが開いていれば、ここに届く） */
    onOpen: function (callback) {
      if (!supported()) return;
      navigator.serviceWorker.addEventListener('message', function (e) {
        if (e.data && e.data.type === 'labcale-open-day') callback(String(e.data.day || ''));
      });
      navigator.serviceWorker.startMessages();
    },
  };
})();
