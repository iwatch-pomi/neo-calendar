import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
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
      appBar: AppBar(title: const Text('アドオン')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              '必要な機能だけをオンにして、自分の生活・研究に合うカレンダーに。',
              style: TextStyle(color: neo.subtle, fontSize: 13),
            ),
          ),
          for (final addon in addonRegistry)
            _AddonCard(addon: addon, enabled: enabled[addon.id] ?? false),
          const SizedBox(height: 12),
          Card(
            color: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(Icons.hourglass_top_rounded, color: neo.subtle),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '新しいアドオンを準備中です。',
                      style: TextStyle(color: neo.subtle),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddonCard extends ConsumerWidget {
  const _AddonCard({required this.addon, required this.enabled});
  final CalendarAddon addon;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled
            ? () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: addon.buildHome))
            : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: addon.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(addon.icon, color: addon.color),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      addon.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      addon.description,
                      style: TextStyle(
                        color: neo.subtle,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                    if (enabled) ...[
                      const SizedBox(height: 8),
                      Text(
                        '開く →',
                        style: TextStyle(
                          color: addon.color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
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
        ),
      ),
    );
  }
}
