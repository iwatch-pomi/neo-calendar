import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../data/change_set.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../calendar/calendar_actions.dart';
import '../home_shell.dart';
import 'schedule_todo_sheet.dart';
import 'todo_editor.dart';

enum TaskFilter {
  all('すべて'),
  today('今日'),
  unscheduled('未配置'),
  done('完了');

  const TaskFilter(this.label);
  final String label;
}

class _TaskFilterNotifier extends Notifier<TaskFilter> {
  @override
  TaskFilter build() => TaskFilter.all;
  void set(TaskFilter f) => state = f;
}

final taskFilterProvider = NotifierProvider<_TaskFilterNotifier, TaskFilter>(
  _TaskFilterNotifier.new,
);

/// クイック追加のひな形。
class _QuickTemplate {
  const _QuickTemplate(this.title, this.minutes, this.icon, this.colorIndex);
  final String title;
  final int minutes;
  final IconData icon;
  final int colorIndex;
}

const _quickTemplates = [
  _QuickTemplate('実験タスク', 60, Icons.science_rounded, 1),
  _QuickTemplate('レポート作成', 90, Icons.description_rounded, 0),
  _QuickTemplate('メール対応', 15, Icons.mail_rounded, 4),
];

/// タスク：ToDoの一覧。予定に入っていないToDo（未配置）を時間に置くための画面。
class TasksScreen extends ConsumerWidget {
  const TasksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final filter = ref.watch(taskFilterProvider);
    final todos = ref.watch(todosProvider).value ?? const <Todo>[];
    final inbox = ref.watch(inboxProvider);
    final placed = ref.watch(todoBlocksProvider);
    final now = ref.watch(clockProvider)();

    DateTime? startOf(Todo t) => placed[t.id]?.start;
    final scheduled =
        todos.where((t) => !t.done && t.scheduledBlockId != null).toList()
          ..sort(
            (a, b) => (startOf(a) ?? DateTime(9999)).compareTo(
              startOf(b) ?? DateTime(9999),
            ),
          );
    final visible = switch (filter) {
      TaskFilter.all => [...inbox, ...scheduled],
      TaskFilter.today => [
        for (final t in todos)
          if (placed[t.id] != null && isSameDay(placed[t.id]!.start, now)) t,
      ]..sort((a, b) => startOf(a)!.compareTo(startOf(b)!)),
      TaskFilter.unscheduled => inbox,
      TaskFilter.done => todos.where((t) => t.done).toList(),
    };
    final total = inbox.fold(Duration.zero, (s, t) => s + t.estimate);

    return Scaffold(
      appBar: AppBar(
        title: const Text('タスク'),
        actions: [
          IconButton(
            tooltip: 'タスクを追加',
            icon: Icon(Icons.add_rounded, color: neo.primary, size: 28),
            onPressed: () => showTodoEditor(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in TaskFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _FilterPill(
                      label: f == TaskFilter.unscheduled && inbox.isNotEmpty
                          ? '${f.label} ${inbox.length}'
                          : f.label,
                      selected: filter == f,
                      onTap: () => ref.read(taskFilterProvider.notifier).set(f),
                    ),
                  ),
              ],
            ),
          ),
          if (inbox.isNotEmpty && filter != TaskFilter.done)
            _UnscheduledSummary(
              count: inbox.length,
              total: total,
              onFill: () async {
                final changes = await ref
                    .read(calendarActionsProvider)
                    .fillFreeTime(dateOnly(now), inbox);
                if (!context.mounted) return;
                if (changes.isEmpty) {
                  showMessage(context, '今日の空き時間に入るタスクがありません');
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
          if (visible.isEmpty)
            NeoCard(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(
                children: [
                  Icon(
                    Icons.celebration_rounded,
                    size: 36,
                    color: neo.primary.withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 8),
                  Text(switch (filter) {
                    TaskFilter.unscheduled => 'すべてのタスクが予定に入っています',
                    TaskFilter.done => '完了したタスクはまだありません',
                    TaskFilter.today => '今日に入っているタスクはありません',
                    TaskFilter.all => 'タスクはありません',
                  }, style: TextStyle(color: neo.subtle)),
                ],
              ),
            )
          else
            NeoCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final (i, t) in visible.indexed) ...[
                    if (i > 0) Divider(height: 1, indent: 52, color: neo.grid),
                    _TaskRow(todo: t, block: placed[t.id], now: now),
                  ],
                ],
              ),
            ),
          const SectionTitle('クイック追加'),
          for (final q in _quickTemplates)
            NeoCard(
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: () => showTodoEditor(
                context,
                initialTitle: q.title,
                initialEstimate: q.minutes,
              ),
              child: Row(
                children: [
                  IconBadge(
                    icon: q.icon,
                    color: neo.flexPalette[q.colorIndex],
                    size: 34,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      q.title,
                      style: TextStyle(
                        color: neo.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    formatDuration(Duration(minutes: q.minutes)),
                    style: TextStyle(color: neo.subtle, fontSize: 12),
                  ),
                ],
              ),
            ),
          NeoCard(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onTap: () => showTodoEditor(context),
            child: Row(
              children: [
                IconBadge(icon: Icons.add_rounded, color: neo.subtle, size: 34),
                const SizedBox(width: 12),
                Text(
                  'その他のタスク',
                  style: TextStyle(color: neo.ink, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Material(
      color: selected ? neo.primary : neo.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? neo.primary : neo.grid),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : neo.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _UnscheduledSummary extends StatelessWidget {
  const _UnscheduledSummary({
    required this.count,
    required this.total,
    required this.onFill,
  });

  final int count;
  final Duration total;
  final VoidCallback onFill;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return NeoCard(
      margin: const EdgeInsets.only(top: 10, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 34,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: neo.primary,
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '件が未配置（合計 ${formatDuration(total)}）',
                  style: TextStyle(color: neo.ink, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'ToDoを予定に変えて、もうタスクを溜めない。',
            style: TextStyle(fontSize: 12.5, color: neo.subtle),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onFill,
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
            label: const Text('今日の空き時間にまとめて入れる'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskRow extends ConsumerWidget {
  const _TaskRow({required this.todo, required this.block, required this.now});
  final Todo todo;

  /// 配置先の予定（未配置なら null）。
  final Block? block;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final overdue = todo.due != null && todo.due!.isBefore(now) && !todo.done;
    final subtitle = [
      formatDuration(todo.estimate),
      if (todo.due != null) '期限 ${formatDayShortWithWeekday(todo.due!)}',
      if (todo.priority == 2) '優先',
    ].join(' · ');
    final b = block;

    return InkWell(
      onTap: () => showTodoEditor(context, todo: todo),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Row(
          children: [
            Checkbox(
              value: todo.done,
              onChanged: (v) => _setDone(context, ref, v ?? false),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    todo.title,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: todo.done ? neo.subtle : neo.ink,
                      decoration: todo.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: overdue ? neo.fixed : neo.subtle,
                    ),
                  ),
                ],
              ),
            ),
            if (todo.done)
              const SizedBox.shrink()
            else if (b != null)
              Pill(
                label: _whenLabel(b.start),
                onTap: () {
                  ref.read(selectedDayProvider.notifier).set(b.start);
                  ref.read(homeTabProvider.notifier).set(HomeTab.home);
                },
              )
            else
              Pill(
                label: '今日へ',
                icon: Icons.bolt_rounded,
                onTap: () => scheduleTodo(context, ref, todo, dateOnly(now)),
              ),
            _menu(context, ref),
          ],
        ),
      ),
    );
  }

  String _whenLabel(DateTime start) {
    if (isSameDay(start, now)) return '今日 ${hm(start)}';
    if (isSameDay(start, addDays(dateOnly(now), 1))) return '明日 ${hm(start)}';
    return '${start.month}/${start.day} ${hm(start)}';
  }

  Widget _menu(BuildContext context, WidgetRef ref) {
    final unscheduled = todo.isUnscheduled;
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert_rounded, color: context.neo.subtle),
      onSelected: (v) async {
        switch (v) {
          case 'tomorrow':
            await scheduleTodo(context, ref, todo, addDays(dateOnly(now), 1));
          case 'pick':
            await _pickTime(context, ref);
          case 'delete':
            // 予定に入っていれば、その予定も一緒に消す
            await applyWithUndo(
              context,
              ref,
              ChangeSet(deleteTodoIds: [todo.id], deleteBlockIds: [?block?.id]),
              '「${todo.title}」を削除しました',
            );
        }
      },
      itemBuilder: (_) => [
        if (unscheduled) ...const [
          PopupMenuItem(value: 'tomorrow', child: Text('明日に入れる')),
          PopupMenuItem(value: 'pick', child: Text('日時を指定して入れる')),
        ],
        const PopupMenuItem(value: 'delete', child: Text('削除')),
      ],
    );
  }

  Future<void> _setDone(BuildContext context, WidgetRef ref, bool done) async {
    final actions = ref.read(calendarActionsProvider);
    final b = block;
    final changes = b != null
        ? await actions.setDone(b, done)
        : ChangeSet(upsertTodos: [todo.copyWith(done: done)]);
    if (!context.mounted) return;
    await applyWithUndo(
      context,
      ref,
      changes,
      done ? '「${todo.title}」を完了にしました' : '未完了に戻しました',
    );
  }

  Future<void> _pickTime(BuildContext context, WidgetRef ref) async {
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
