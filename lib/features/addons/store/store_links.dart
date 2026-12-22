import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/page_url/page_url.dart';
import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import '../addon_registry.dart';
import '../addons_screen.dart';
import '../plan_pack/plan_pack_addon.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../theme/theme_addon.dart';
import 'store_pack_service.dart';

/// アドオンストア（Webサイト）からアプリを開くリンク。
/// - `neocalendar://addon/<アドオンID>` … そのアドオンの紹介（プレビューと「オンにする」）を開く
/// - `neocalendar://pack/<パックID>`   … ストアの予定パックを取り込む
/// - `neocalendar://theme/<着せかえID>` … ストアの着せかえ（色とデザイン）を追加する
/// - `neocalendar://icon/<アイコンID>`  … アプリのアイコンを変える（画像はアプリに入っているもの）
sealed class StoreLink {
  const StoreLink(this.id);
  final String id;
}

class AddonLink extends StoreLink {
  const AddonLink(super.id);
  @override
  bool operator ==(Object other) => other is AddonLink && other.id == id;
  @override
  int get hashCode => Object.hash('addon', id);
}

class PackLink extends StoreLink {
  const PackLink(super.id);
  @override
  bool operator ==(Object other) => other is PackLink && other.id == id;
  @override
  int get hashCode => Object.hash('pack', id);
}

class ThemeLink extends StoreLink {
  const ThemeLink(super.id);
  @override
  bool operator ==(Object other) => other is ThemeLink && other.id == id;
  @override
  int get hashCode => Object.hash('theme', id);
}

class IconLink extends StoreLink {
  const IconLink(super.id);
  @override
  bool operator ==(Object other) => other is IconLink && other.id == id;
  @override
  int get hashCode => Object.hash('icon', id);
}

/// リンクを読む。ラボカレのストアのリンクでなければ null。
StoreLink? parseStoreLink(Uri uri) {
  if (uri.scheme != 'neocalendar') return null;
  // neocalendar://addon/x は host が addon、neocalendar:///addon/x は path に入る
  final parts = [
    if (uri.host.isNotEmpty) uri.host,
    ...uri.pathSegments.where((s) => s.isNotEmpty),
  ];
  if (parts.length != 2 || !isValidStoreId(parts[1])) return null;
  return switch (parts[0]) {
    'addon' => AddonLink(parts[1]),
    'pack' => PackLink(parts[1]),
    'theme' => ThemeLink(parts[1]),
    'icon' => IconLink(parts[1]),
    _ => null,
  };
}

/// Web 版：ストアのページから開いたときの行き先。
/// ストアは `https://<Web版>/?store=theme/<着せかえID>` のように、アプリのリンクと同じ形を `store` に入れて開く。
/// アイコンの変更はスマホのアプリだけなので、Web では受け付けない。
StoreLink? parseWebStoreLink(Uri page) {
  final value = page.queryParameters['store'];
  if (value == null || value.isEmpty || value.length > 100) return null;
  final link = parseStoreLink(Uri(scheme: 'neocalendar', path: '/$value'));
  return link is IconLink ? null : link;
}

/// Web 版で、このページを開いた URL（スマホのアプリでは null）。
final pageUriProvider = Provider<Uri?>((ref) => kIsWeb ? Uri.base : null);

/// Web 版で、使い終わったストアのリンクを URL から消す（テストでは差し替える）。
final removePageQueryProvider = Provider<void Function()>(
  (ref) => removePageQuery,
);

/// 届いたリンク（起動したときのリンクを含む）。iPhone・Android 以外では何も届かない。
final storeLinkStreamProvider = Provider<Stream<Uri>>((ref) {
  if (kIsWeb) return const Stream.empty();
  return switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.android => AppLinks().uriLinkStream,
    _ => const Stream.empty(),
  };
});

/// ストアのリンクを受け取って開く。ホーム（サインイン後）を包む。
/// アプリの中で開いたブラウザ（ストアのページ）を閉じる。開いていなければ何もしない。
final closeInAppBrowserProvider = Provider<void Function()>(
  (ref) => () {
    if (kIsWeb) return;
    try {
      unawaited(closeInAppWebView().catchError((Object _) {}));
    } catch (_) {}
  },
);

class StoreLinkHandler extends ConsumerStatefulWidget {
  const StoreLinkHandler({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<StoreLinkHandler> createState() => _StoreLinkHandlerState();
}

class _StoreLinkHandlerState extends ConsumerState<StoreLinkHandler> {
  StreamSubscription<Uri>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = ref.read(storeLinkStreamProvider).listen(_onUri);
    // Web 版：ストアのページから開いたら、スマホと同じ確認を出す
    // （サインインの前に開いても、URL に残っているので、サインインのあとに出る）
    final page = ref.read(pageUriProvider);
    final webLink = page == null ? null : parseWebStoreLink(page);
    if (webLink != null) {
      ref.read(removePageQueryProvider)();
      _open(webLink);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _onUri(Uri uri) {
    final link = parseStoreLink(uri);
    if (link == null || !mounted) return;
    // アプリの中のブラウザでストアを開いていたら閉じて、確認の画面が見えるようにする
    ref.read(closeInAppBrowserProvider)();
    _open(link);
  }

  void _open(StoreLink link) {
    // 画面の準備ができてから開く（何も動いていないときでも次の描画を起こす）
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) openStoreLink(context, link);
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// リンクの行き先を開く。
Future<void> openStoreLink(BuildContext context, StoreLink link) async {
  switch (link) {
    case AddonLink(:final id):
      final addon = addonById(id);
      if (addon == null) {
        showMessage(context, 'このアドオンは、アプリを最新にすると使えます');
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => AddonPreviewScreen(addon: addon),
        ),
      );
    case PackLink(:final id):
      await showStorePackSheet(context, id);
    case ThemeLink(:final id):
      await showStoreThemeSheet(context, id);
    case IconLink(:final id):
      final icon = appIconById(id);
      if (icon == null) {
        showMessage(context, 'このアイコンは、アプリを最新にすると使えます');
        return;
      }
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => _StoreIconSheet(icon: icon),
      );
  }
}

/// ストアから読めなかったときの文。[what] は「予定パック」「着せかえ」。
String storeErrorText(Object e, String what) => switch (e) {
  ThemeFormatException(:final message) => message,
  StorePackException(:final message)
      when message.startsWith('ストア') || message.startsWith(what) =>
    message,
  StorePackException(:final message) when message.startsWith('中身') =>
    '$whatの$message',
  StorePackException(:final message) when message.startsWith('読') =>
    '$whatを$message',
  StorePackException(:final message) => '$whatが$message',
  _ => '$whatを読み込めませんでした',
};

/// アドオンがオフなら、オンにする（ストアから追加したものを使えるように）。
Future<void> _ensureAddonEnabled(WidgetRef ref, String addonId) async {
  final enabled = ref.read(addonEnabledProvider).value ?? const {};
  final addon = addonById(addonId);
  if (!(enabled[addonId] ?? addon?.defaultEnabled ?? false)) {
    await ref.read(repositoryProvider).setAddonEnabled(addonId, true);
  }
}

/// ストアの予定パックを確かめて、予定パックに追加する。
Future<void> showStorePackSheet(BuildContext context, String packId) async {
  final added = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _StorePackSheet(packId: packId),
  );
  if (added == true && context.mounted) {
    showMessage(context, '予定パックが使えるようになりました！');
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const PlanPackHomeScreen()));
  }
}

class _StorePackSheet extends ConsumerStatefulWidget {
  const _StorePackSheet({required this.packId});
  final String packId;

  @override
  ConsumerState<_StorePackSheet> createState() => _StorePackSheetState();
}

class _StorePackSheetState extends ConsumerState<_StorePackSheet> {
  bool _busy = false;

  Future<void> _add(PlanPack pack) async {
    setState(() => _busy = true);
    try {
      final repo = ref.read(repositoryProvider);
      await repo.savePlanPack(pack);
      await _ensureAddonEnabled(ref, PlanPackAddon.addonId);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(context, '追加できませんでした');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final pack = ref.watch(storePackProvider(widget.packId));
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: pack.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud_off_rounded, color: neo.subtle, size: 36),
                const SizedBox(height: 8),
                Text(
                  storeErrorText(e, '予定パック'),
                  key: const ValueKey('store-pack-error'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: neo.ink),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(storePackProvider(widget.packId)),
                  child: const Text('もう一度読み込む'),
                ),
              ],
            ),
          ),
          data: (p) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  'アドオンストアの予定パック',
                  style: TextStyle(color: neo.subtle, fontSize: 12),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  p.name,
                  key: const ValueKey('store-pack-name'),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    color: neo.ink,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  '${p.items.length}件 · ${formatDuration(p.span)}',
                  style: TextStyle(color: neo.subtle, fontSize: 12.5),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final item in p.items)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          item.kind == BlockKind.fixed
                              ? Icons.lock_outline_rounded
                              : Icons.drag_handle_rounded,
                          color: neo.subtle,
                          size: 20,
                        ),
                        title: Text(item.title),
                        trailing: Text(
                          '${_offset(item.offsetMin)}〜'
                          '${_offset(item.offsetMin + item.durationMin)}',
                          style: TextStyle(color: neo.subtle, fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Text(
                  '時間は開始からの目安です。登録するときに開始の日時を選べます。',
                  style: TextStyle(color: neo.subtle, fontSize: 11.5),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  key: const ValueKey('store-pack-add'),
                  onPressed: _busy ? null : () => _add(p),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('予定パックに追加'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 開始からの時間（0:00 形式）。
String _offset(int minutes) =>
    '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}';

/// ストアの着せかえを確かめて、追加する。
Future<void> showStoreThemeSheet(BuildContext context, String themeId) async {
  final added = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _StoreThemeSheet(themeId: themeId),
  );
  if (added != null && context.mounted) {
    showMessage(context, '着せかえ「$added」が使えるようになりました！');
  }
}

class _StoreThemeSheet extends ConsumerStatefulWidget {
  const _StoreThemeSheet({required this.themeId});
  final String themeId;

  @override
  ConsumerState<_StoreThemeSheet> createState() => _StoreThemeSheetState();
}

class _StoreThemeSheetState extends ConsumerState<_StoreThemeSheet> {
  bool _busy = false;

  Future<void> _add(AppTheme theme) async {
    setState(() => _busy = true);
    try {
      await saveThemeConfig(
        ref,
        ref.read(themeSettingsProvider).install(theme),
      );
      await _ensureAddonEnabled(ref, themeAddonId);
      if (mounted) Navigator.of(context).pop(theme.name);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(context, '追加できませんでした');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final theme = ref.watch(storeThemeProvider(widget.themeId));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: theme.when(
          loading: () => const SizedBox(
            height: 200,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => SizedBox(
            height: 200,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  storeErrorText(e, '着せかえ'),
                  key: const ValueKey('store-theme-error'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: neo.ink),
                ),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(storeThemeProvider(widget.themeId)),
                  child: const Text('もう一度'),
                ),
              ],
            ),
          ),
          data: (t) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'アドオンストアの着せかえ',
                style: TextStyle(color: neo.subtle, fontSize: 12),
              ),
              const SizedBox(height: 2),
              Text(
                t.name,
                key: const ValueKey('store-theme-name'),
                style: TextStyle(
                  color: neo.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '角：${t.corner.label}　予定：${t.events.label}',
                style: TextStyle(color: neo.subtle, fontSize: 12),
              ),
              ThemeSample(colors: t.colors()),
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const ValueKey('store-theme-add'),
                onPressed: _busy ? null : () => _add(t),
                icon: const Icon(Icons.palette_outlined),
                label: const Text('この着せかえにする'),
                style: FilledButton.styleFrom(
                  backgroundColor: t.primary,
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoreIconSheet extends ConsumerStatefulWidget {
  const _StoreIconSheet({required this.icon});
  final AppIconOption icon;

  @override
  ConsumerState<_StoreIconSheet> createState() => _StoreIconSheetState();
}

class _StoreIconSheetState extends ConsumerState<_StoreIconSheet> {
  bool _busy = false;

  Future<void> _set() async {
    setState(() => _busy = true);
    try {
      await setAppIcon(ref, widget.icon);
      await _ensureAddonEnabled(ref, themeAddonId);
      if (mounted) {
        Navigator.of(context).pop();
        showMessage(context, 'アイコンを「${widget.icon.name}」にしました');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(context, 'アイコンを変えられませんでした');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final supported = ref.watch(appIconSupportedProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('アプリのアイコン', style: TextStyle(color: neo.subtle, fontSize: 12)),
            const SizedBox(height: 12),
            Center(
              child: AppIconTile(icon: widget.icon, selected: false, size: 96),
            ),
            const SizedBox(height: 16),
            if (supported.value == false)
              Text(
                'この端末では、アプリのアイコンを変えられません。',
                key: const ValueKey('store-icon-unsupported'),
                textAlign: TextAlign.center,
                style: TextStyle(color: neo.subtle),
              )
            else
              FilledButton(
                key: const ValueKey('store-icon-set'),
                onPressed: _busy || supported.value != true ? null : _set,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('このアイコンにする'),
              ),
          ],
        ),
      ),
    );
  }
}
