import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../data/change_set.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../calendar/calendar_actions.dart';
import 'schedule_todo_sheet.dart';
import 'todo_editor.dart';

/// 受信箱：まだ予定に入っていないToDo。
///
/// ここに溜まったままのToDoは消化されない、という前提で、
/// 「今日に入れる」「空き時間にまとめて入れる」への導線を目立たせる。
class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final inbox = ref.watch(inboxProvider);
    final todos = ref.watch(todosProvider).value ?? const <Todo>[];
    final scheduled = todos.where((t) => !t.done && t.scheduledBlockId != null);
    final done = todos.where((t) => t.done).toList();
    final total = inbox.fold(Duration.zero, (s, t) => s + t.estimate);
    final now = ref.watch(clockProvider)();

    return Scaffold(
      appBar: AppBar(title: const Text('受信箱')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 100),
        children: [
          _Header(
            count: inbox.length,
            total: total,
            scheduled: scheduled.length,
            onFill: inbox.isEmpty
                ? null
                : () async {
                    final today = dateOnly(now);
                    final changes = await ref
                        .read(calendarActionsProvider)
                        .fillFreeTime(today, inbox);
                    if (!context.mounted) return;
                    if (changes.isEmpty) {
                      showMessage(context, '今日の空き時間に入るToDoがありません');
                      return;
                    }
                    await applyWithUndo(
                      context,
                      ref,
                      changes,
                      '${changes.upsertBlocks.length}件を今日の空き時間に入れました',
                    );
                  },
          ),
          const SizedBox(height: 8),
          if (inbox.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(Icons.celebration_rounded, size: 48, color: neo.subtle),
                  const SizedBox(height: 8),
                  Text(
                    'すべてのToDoが予定に入っています',
                    style: TextStyle(color: neo.subtle),
                  ),
                ],
              ),
            ),
          for (final t in inbox) _TodoTile(todo: t),
          if (done.isNotEmpty)
            ExpansionTile(
              title: Text('完了 ${done.length}件'),
              children: [for (final t in done) _TodoTile(todo: t)],
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => showTodoEditor(context),
        icon: const Icon(Icons.add_task_rounded),
        label: const Text('ToDo'),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.count,
    required this.total,
    required this.scheduled,
    required this.onFill,
  });

  final int count;
  final Duration total;
  final int scheduled;
  final VoidCallback? onFill;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    color: count == 0 ? neo.subtle : neo.fixed,
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('件が未配置（合計 ${formatDuration(total)}）'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '予定に入れないToDoは、溜まるだけ。時間に置いて消化しよう。'
              '${scheduled > 0 ? '\n予定に入っているToDo：$scheduled件' : ''}',
              style: TextStyle(fontSize: 12.5, color: neo.subtle, height: 1.4),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onFill,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('今日の空き時間にまとめて入れる'),
              style: FilledButton.styleFrom(
                backgroundColor: scheme.primary,
                minimumSize: const Size.fromHeight(44),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodoTile extends ConsumerWidget {
  const _TodoTile({required this.todo});
  final Todo todo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final now = ref.read(clockProvider)();
    final overdue = todo.due != null && todo.due!.isBefore(now) && !todo.done;
    final subtitle = [
      formatDuration(todo.estimate),
      if (todo.due != null) '期限 ${formatDayShortWithWeekday(todo.due!)}',
      if (todo.priority == 2) '優先',
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 4, right: 4),
        leading: Checkbox(
          value: todo.done,
          onChanged: (v) => applyWithUndo(
            context,
            ref,
            ChangeSet(upsertTodos: [todo.copyWith(done: v ?? false)]),
            v == true ? '「${todo.title}」を完了にしました' : '未完了に戻しました',
          ),
        ),
        title: Text(
          todo.title,
          style: TextStyle(
            decoration: todo.done ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: overdue ? neo.fixed : neo.subtle),
        ),
        onTap: () => showTodoEditor(context, todo: todo),
        trailing: todo.done
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        scheduleTodo(context, ref, todo, dateOnly(now)),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: const Text('今日へ'),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      switch (v) {
                        case 'tomorrow':
                          await scheduleTodo(
                            context,
                            ref,
                            todo,
                            addDays(dateOnly(now), 1),
                          );
                        case 'pick':
                          await _pickTime(context, ref, now);
                        case 'delete':
                          await applyWithUndo(
                            context,
                            ref,
                            ChangeSet(deleteTodoIds: [todo.id]),
                            '「${todo.title}」を削除しました',
                          );
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'tomorrow', child: Text('明日に入れる')),
                      PopupMenuItem(value: 'pick', child: Text('日時を指定して入れる')),
                      PopupMenuItem(value: 'delete', child: Text('削除')),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _pickTime(
    BuildContext context,
    WidgetRef ref,
    DateTime now,
  ) async {
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: dateOnly(now).subtract(const Duration(days: 30)),
      lastDate: DateTime(2100),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(ceilTo(now)),
    );
    if (time == null || !context.mounted) return;
    final start = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    await applyWithUndo(
      context,
      ref,
      ref.read(calendarActionsProvider).scheduleTodoAt(todo, start),
      '「${todo.title}」を${formatDateTime(start)}に入れました',
    );
  }
}
