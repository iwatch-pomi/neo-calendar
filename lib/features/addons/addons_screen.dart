import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/open_url.dart';
import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import 'addon.dart';
import 'addon_switch.dart';
import 'addon_request_screen.dart';
import 'addon_registry.dart';
import 'store/store_pack_service.dart';

/// アドオン一覧：カレンダーを自分向けにカスタムする。
class AddonsScreen extends ConsumerWidget {
  const AddonsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final enabled = ref.watch(addonEnabledProvider).value ?? const {};
    final storeUrl = ref.watch(addonStoreUrlProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
          children: [
            PageHeader(
              padding: const EdgeInsets.fromLTRB(6, 12, 0, 4),
              title: 'アドオン',
              subtitle: '研究・学習・日常に合わせて、カレンダーをカスタマイズできます',
              actions: [
                // アドオンストア（着せかえ・予定パックなど）への入口
                if (storeUrl.isNotEmpty)
                  TextButton.icon(
                    key: const ValueKey('addons-store'),
                    onPressed: () => openUrl(context, storeUrl),
                    icon: const Icon(Icons.storefront_rounded, size: 20),
                    label: const Text('ストア'),
                  ),
              ],
            ),
            SectionLabel('アドオン一覧', count: addonRegistry.length),
            for (final addon in addonRegistry)
              _AddonRow(
                addon: addon,
                enabled: enabled[addon.id] ?? addon.defaultEnabled,
              ),
            const SizedBox(height: 4),
            NeoCard(
              key: const ValueKey('addon-more'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AddonRequestScreen(),
                ),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, color: neo.subtle, size: 20),
                  const SizedBox(width: 6),
                  Text(
                    '他のアドオンを探す',
                    style: TextStyle(
                      color: neo.subtle,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddonRow extends ConsumerWidget {
  const _AddonRow({required this.addon, required this.enabled});
  final CalendarAddon addon;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final previews = addon.previews;
    return NeoCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      onTap: enabled
          ? () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: addon.buildHome))
          : () => showMessage(context, 'スイッチをオンにすると使えます'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(icon: addon.icon, color: addon.color, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      addon.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: neo.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      addon.tagline,
                      style: TextStyle(color: neo.subtle, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Switch(
                key: ValueKey('addon-switch-${addon.id}'),
                value: enabled,
                onChanged: (v) async {
                  final done = await setAddonOn(context, ref, addon, v);
                  if (v && done && context.mounted) {
                    showMessage(
                      context,
                      '「${addon.name}」をオンにしました。${addon.whereToUse ?? '「開く」から使えます'}',
                    );
                  }
                },
              ),
            ],
          ),
          // オンのときは、どこで使えるかと「開く」を出す
          if (enabled)
            Container(
              key: ValueKey('addon-enabled-${addon.id}'),
              margin: const EdgeInsets.fromLTRB(0, 10, 6, 0),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(
                color: neo.primarySoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      addon.whereToUse ?? '「開く」から使えます',
                      style: TextStyle(
                        fontSize: 12,
                        color: neo.ink,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: ValueKey('addon-open-${addon.id}'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: () => Navigator.of(
                      context,
                    ).push(MaterialPageRoute<void>(builder: addon.buildHome)),
                    child: const Text('開く'),
                  ),
                ],
              ),
            ),
          if (previews.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: _thumbHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 6),
                itemCount: previews.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) => _Thumbnail(
                  key: ValueKey('addon-preview-${addon.id}-$i'),
                  preview: previews[i],
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (_) =>
                          AddonPreviewScreen(addon: addon, initialIndex: i),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

const _thumbHeight = 132.0;

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({super.key, required this.preview, required this.onTap});
  final AddonPreview preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Semantics(
      button: true,
      label: '画像を大きく見る：${preview.caption}',
      child: GestureDetector(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: neo.grid),
            borderRadius: BorderRadius.circular(10),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Image.asset(
              preview.asset,
              height: _thumbHeight,
              cacheHeight: (_thumbHeight * dpr).round(),
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => SizedBox(
                width: _thumbHeight,
                child: Icon(Icons.image_outlined, color: neo.subtle),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// アドオンのプレビュー画像を大きく見る画面。左右にめくれる。
class AddonPreviewScreen extends ConsumerStatefulWidget {
  const AddonPreviewScreen({
    super.key,
    required this.addon,
    this.initialIndex = 0,
  });

  final CalendarAddon addon;
  final int initialIndex;

  @override
  ConsumerState<AddonPreviewScreen> createState() => _AddonPreviewScreenState();
}

class _AddonPreviewScreenState extends ConsumerState<AddonPreviewScreen> {
  late final _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final addon = widget.addon;
    final previews = addon.previews;
    final enabledMap = ref.watch(addonEnabledProvider).value ?? const {};
    final enabled = enabledMap[addon.id] ?? addon.defaultEnabled;

    return Scaffold(
      appBar: AppBar(
        title: Text(addon.name),
        leading: IconButton(
          tooltip: '閉じる',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: previews.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: neo.grid),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(13),
                        child: Image.asset(
                          previews[i].asset,
                          fit: BoxFit.contain,
                          semanticLabel: previews[i].caption,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (previews.length > 1)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < previews.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _index ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == _index ? neo.primary : neo.grid,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
              child: Text(
                previews.isEmpty ? '' : previews[_index].caption,
                key: const ValueKey('addon-preview-caption'),
                textAlign: TextAlign.center,
                style: TextStyle(color: neo.ink, fontSize: 14, height: 1.6),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: enabled
                  ? OutlinedButton(
                      onPressed: () => Navigator.of(context)
                        ..pop()
                        ..push(
                          MaterialPageRoute<void>(builder: addon.buildHome),
                        ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: const Text('開く'),
                    )
                  : FilledButton(
                      key: const ValueKey('addon-preview-enable'),
                      onPressed: () async {
                        final on = await setAddonOn(context, ref, addon, true);
                        if (on && context.mounted) {
                          showMessage(
                            context,
                            '「${addon.name}」をオンにしました。${addon.whereToUse ?? '「開く」から使えます'}',
                          );
                        }
                      },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: const Text('オンにする'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
