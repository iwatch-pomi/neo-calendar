import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import 'calendar_actions.dart';

/// 今以降に残っている、ずらせる予定の件数。
int pendingFlexCount(List<Block> blocks, DateTime now) =>
    blocks.where((b) => b.isFlex && !b.isDone && b.end.isAfter(now)).length;

/// 「+5分 / +15分 / +30分 / 指定」のボタン列。バーと収納の両方で使う。
class ShiftChips extends ConsumerWidget {
  const ShiftChips({super.key, required this.enabled, this.onDone});

  final bool enabled;

  /// ずらし終えた（または指定をキャンセルした）あとに呼ばれる。
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;

    Widget chip(
      String label,
      VoidCallback onTap, {
      Key? key,
      bool strong = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Material(
          key: key,
          color: strong ? neo.primary : neo.primarySoft,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: enabled ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: !enabled
                      ? neo.subtle
                      : (strong ? Colors.white : neo.primary),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Future<void> shift(Duration d) async {
      await runShift(context, ref, d);
      onDone?.call();
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final m in const [5, 15, 30])
          chip(
            '+$m分',
            () => shift(Duration(minutes: m)),
            key: ValueKey('shift-$m'),
            strong: m == 15,
          ),
        chip('指定', () async {
          final minutes = await pickCustomShift(context);
          if (minutes != null && context.mounted) {
            await shift(Duration(minutes: minutes));
          } else {
            onDone?.call();
          }
        }),
      ],
    );
  }
}

/// 画面下の控えめな1行バー。押すと、今以降のずらせる予定をまとめて後ろへずらす。
class ShiftBar extends ConsumerWidget {
  const ShiftBar({super.key, required this.blocks});

  /// 表示中の日（=今日）の予定。件数表示に使う。
  final List<Block> blocks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final now = ref.watch(nowTickerProvider).value ?? ref.read(clockProvider)();
    final pending = pendingFlexCount(blocks, now);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: neo.card,
        border: Border(top: BorderSide(color: neo.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  pending == 0 ? 'ずらせる予定なし' : '遅れた？',
                  style: TextStyle(
                    fontSize: 13,
                    color: neo.subtle,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              ShiftChips(enabled: pending > 0),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「指定」で何分ずらすかを選ぶ。
Future<int?> pickCustomShift(BuildContext context) {
  return showDialog<int>(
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
            child: const Text('タスクに戻す'),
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
    OverflowChoice.inbox => '、${result.overflow.length}件をタスクへ',
    OverflowChoice.keep => '',
  };
  await applyWithUndo(
    context,
    ref,
    changes,
    '+${formatDuration(delta)} 自動で調整しました（$movedCount件$suffix）',
  );
}
