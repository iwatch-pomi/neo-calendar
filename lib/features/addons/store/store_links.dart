import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import '../addon_registry.dart';
import '../addons_screen.dart';
import '../plan_pack/plan_pack_addon.dart';
import 'store_pack_service.dart';

/// アドオンストア（Webサイト）からアプリを開くリンク。
/// - `neocalendar://addon/<アドオンID>` … そのアドオンの紹介（プレビューと「オンにする」）を開く
/// - `neocalendar://pack/<パックID>`   … ストアの予定パックを取り込む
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

/// リンクを読む。NeoCalendar のストアのリンクでなければ null。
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
    _ => null,
  };
}

/// 届いたリンク（起動したときのリンクを含む）。iPhone・Android 以外では何も届かない。
final storeLinkStreamProvider = Provider<Stream<Uri>>((ref) {
  if (kIsWeb) return const Stream.empty();
  return switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.android => AppLinks().uriLinkStream,
    _ => const Stream.empty(),
  };
});

/// ストアのリンクを受け取って開く。ホーム（サインイン後）を包む。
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
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _onUri(Uri uri) {
    final link = parseStoreLink(uri);
    if (link == null || !mounted) return;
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
    showMessage(context, '予定パックに追加しました');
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
      // 予定パックのアドオンがオフなら、オンにする（追加したパックを使えるように）
      final enabled = ref.read(addonEnabledProvider).value ?? const {};
      final addon = addonById(PlanPackAddon.addonId);
      if (!(enabled[PlanPackAddon.addonId] ?? addon?.defaultEnabled ?? false)) {
        await repo.setAddonEnabled(PlanPackAddon.addonId, true);
      }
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
                  e is StorePackException ? e.message : '予定パックを読めませんでした',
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
