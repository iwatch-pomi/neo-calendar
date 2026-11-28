import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import 'calendar_actions.dart';

final _compactButton = ButtonStyle(
  padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 4)),
  visualDensity: VisualDensity.compact,
);

/// 画面下の「ずらしバー」。押すと、今以降のずらせる予定をまとめて後ろへずらす。
class ShiftBar extends ConsumerWidget {
  const ShiftBar({super.key, required this.blocks});

  /// 表示中の日（=今日）の予定。件数表示に使う。
  final List<Block> blocks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final now = ref.watch(nowTickerProvider).value ?? ref.read(clockProvider)();
    final pending = blocks
        .where((b) => b.isFlex && !b.isDone && b.end.isAfter(now))
        .length;

    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      elevation: 6,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.hourglass_bottom_rounded,
                    size: 16,
                    color: neo.subtle,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      pending == 0
                          ? 'ずらせる予定はありません'
                          : '押してる？ ずらせる予定$pending件を後ろへ',
                      style: TextStyle(fontSize: 12.5, color: neo.subtle),
                    ),
                  ),
                  Icon(Icons.lock_rounded, size: 13, color: neo.fixed),
                  const SizedBox(width: 2),
                  Text(
                    'は動きません',
                    style: TextStyle(fontSize: 11.5, color: neo.subtle),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final m in const [5, 15, 30])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: FilledButton.tonal(
                          style: _compactButton,
                          key: ValueKey('shift-$m'),
                          onPressed: pending == 0
                              ? null
                              : () => runShift(
                                  context,
                                  ref,
                                  Duration(minutes: m),
                                ),
                          child: Text('+$m分'),
                        ),
                      ),
                    ),
                  Expanded(
                    child: OutlinedButton(
                      style: _compactButton,
                      onPressed: pending == 0
                          ? null
                          : () => _custom(context, ref),
                      child: const Text('指定'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _custom(BuildContext context, WidgetRef ref) async {
    final minutes = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('どれだけずらす？'),
        children: [
          for (final m in const [10, 20, 45, 60, 90, 120])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, m),
              child: Text('+${formatDuration(Duration(minutes: m))}'),
            ),
        ],
      ),
    );
    if (minutes != null && context.mounted) {
      await runShift(context, ref, Duration(minutes: minutes));
    }
  }
}

/// 一括ずらしを実行する（溢れた予定があれば扱いを聞く）。
Future<void> runShift(
  BuildContext context,
  WidgetRef ref,
  Duration delta,
) async {
  final actions = ref.read(calendarActionsProvider);
  final now = ref.read(clockProvider)();
  final result = await actions.previewShift(now, delta);
  if (!context.mounted) return;
  if (result.isEmpty) {
    showMessage(context, 'ずらせる予定がありません');
    return;
  }
  var choice = OverflowChoice.keep;
  if (result.overflow.isNotEmpty) {
    final picked = await showDialog<OverflowChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${result.overflow.length}件が今日に収まりません'),
        content: Text(result.overflow.map((b) => '・${b.title}').join('\n')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, OverflowChoice.keep),
            child: const Text('そのまま'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, OverflowChoice.inbox),
            child: const Text('受信箱へ戻す'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, OverflowChoice.tomorrow),
            child: const Text('明日へ回す'),
          ),
        ],
      ),
    );
    if (picked == null) return;
    choice = picked;
  }
  final changes = await actions.buildShiftChanges(result, choice, now);
  if (!context.mounted) return;
  final movedCount = result.moved.length;
  final suffix = switch (choice) {
    _ when result.overflow.isEmpty => '',
    OverflowChoice.tomorrow => '、${result.overflow.length}件を明日へ',
    OverflowChoice.inbox => '、${result.overflow.length}件を受信箱へ',
    OverflowChoice.keep => '',
  };
  await applyWithUndo(
    context,
    ref,
    changes,
    '$movedCount件を${formatDuration(delta)}後ろへずらしました$suffix',
  );
}
