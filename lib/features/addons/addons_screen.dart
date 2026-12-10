import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import 'addon.dart';
import 'addon_registry.dart';

/// アドオン一覧：カレンダーを自分向けにカスタムする。
class AddonsScreen extends ConsumerWidget {
  const AddonsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final enabled = ref.watch(addonEnabledProvider).value ?? const {};

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
          children: [
            const PageHeader(
              padding: EdgeInsets.fromLTRB(6, 12, 0, 4),
              title: 'アドオン',
              subtitle: '研究・学習・日常に合わせて、カレンダーをカスタマイズできます',
            ),
            SectionLabel('アドオン一覧', count: addonRegistry.length),
            for (final addon in addonRegistry)
              _AddonRow(
                addon: addon,
                enabled: enabled[addon.id] ?? addon.defaultEnabled,
              ),
            const SizedBox(height: 4),
            NeoCard(
              onTap: () => showMessage(context, '新しいアドオンは準備中です'),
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
    return NeoCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      onTap: enabled
          ? () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: addon.buildHome))
          : () => showMessage(context, 'スイッチをオンにすると使えます'),
      child: Row(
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
            value: enabled,
            onChanged: (v) =>
                ref.read(repositoryProvider).setAddonEnabled(addon.id, v),
          ),
        ],
      ),
    );
  }
}
