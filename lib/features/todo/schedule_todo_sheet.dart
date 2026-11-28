import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../calendar/calendar_actions.dart';

/// ToDoを [day] の [from] 以降の空き時間に入れる。入らなければ翌日の朝以降へ。
Future<void> scheduleTodo(
  BuildContext context,
  WidgetRef ref,
  Todo todo,
  DateTime day, {
  DateTime? from,
}) async {
  final actions = ref.read(calendarActionsProvider);
  var block = await actions.findSlotForTodo(todo, day, from: from);
  var target = day;
  if (block == null) {
    target = addDays(dateOnly(day), 1);
    block = await actions.findSlotForTodo(todo, target);
  }
  if (!context.mounted) return;
  if (block == null) {
    showMessage(context, '空き時間が見つかりませんでした');
    return;
  }
  final when = isSameDay(target, day) ? '' : '${formatDay(block.start)} ';
  await applyWithUndo(
    context,
    ref,
    actions.scheduleTodoAt(todo, block.start, block: block),
    '「${todo.title}」を $when${formatRange(block.start, block.end)} に入れました',
  );
}

/// 受信箱からToDoを選んで [day] のタイムラインに入れる。
Future<void> pickAndScheduleTodo(
  BuildContext context,
  WidgetRef ref, {
  required DateTime day,
  DateTime? from,
}) async {
  final todo = await _pickTodo(context, from: from);
  if (todo == null || !context.mounted) return;
  await scheduleTodo(context, ref, todo, day, from: from);
}

Future<Todo?> _pickTodo(BuildContext context, {DateTime? from}) {
  return showModalBottomSheet<Todo>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        final inbox = ref.watch(inboxProvider);
        final neo = context.neo;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  from == null ? '未配置のタスクを予定に入れる' : '${hm(from)} 以降の空き時間に入れる',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (inbox.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    '未配置のタスクはありません',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: neo.subtle),
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final t in inbox)
                      ListTile(
                        leading: const Icon(Icons.radio_button_unchecked),
                        title: Text(t.title),
                        subtitle: Text(formatDuration(t.estimate)),
                        trailing: const Icon(Icons.add_circle_outline),
                        onTap: () => Navigator.pop(sheetContext, t),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    ),
  );
}
