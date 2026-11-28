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
  const _QuickTemplate(this.title, this.minutes, this.icon);
  final String title;
  final int minutes;
  final IconData icon;
}

const _quickTemplates = [
  _QuickTemplate('実験タスク', 60, Icons.science_rounded),
  _QuickTemplate('レポート作成', 90, Icons.description_rounded),
  _QuickTemplate('メール対応', 15, Icons.mail_rounded),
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

    final fillable =
        inbox.isNotEmpty &&
        (filter == TaskFilter.all || filter == TaskFilter.unscheduled);

    Future<void> fill() async {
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
    }

    List<Widget> section(String label, List<Todo> items) => [
      SectionLabel(label, count: items.length),
      for (final t in items) _TaskRow(todo: t, block: placed[t.id], now: now),
    ];

    final sections = switch (filter) {
      TaskFilter.all => [
        if (inbox.isNotEmpty) ...section('未配置', inbox),
        if (scheduled.isNotEmpty) ...section('予定に入れた', scheduled),
      ],
      _ => visible.isEmpty ? <Widget>[] : section(filter.label, visible),
    };

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PageHeader(
              overline: formatLongDate(now),
              title: 'タスク',
              subtitle: inbox.isEmpty
                  ? 'すべて予定に入っています'
                  : '未配置 ${inbox.length}件 · ${formatDuration(total)}',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
              child: PillSelector<TaskFilter>(
                options: [for (final f in TaskFilter.values) (f, f.label)],
                selected: filter,
                onSelected: ref.read(taskFilterProvider.notifier).set,
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 100),
                children: [
                  if (fillable)
                    NeoCard(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                      onTap: fill,
                      child: Row(
                        children: [
                          Icon(Icons.auto_awesome_outlined, color: neo.ink),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '今日の空き時間にまとめて入れる',
                                  style: TextStyle(
                                    color: neo.ink,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'ToDoを予定に変えて、もうタスクを溜めない',
                                  style: TextStyle(
                                    color: neo.subtle,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, color: neo.subtle),
                        ],
                      ),
                    ),
                  if (sections.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Text(
                        switch (filter) {
                          TaskFilter.unscheduled => 'すべてのタスクが予定に入っています',
                          TaskFilter.done => '完了したタスクはまだありません',
                          TaskFilter.today => '今日に入っているタスクはありません',
                          TaskFilter.all => 'タスクはありません',
                        },
                        textAlign: TextAlign.center,
                        style: TextStyle(color: neo.subtle),
                      ),
                    )
                  else
                    ...sections,
                  const SectionLabel('クイック追加'),
                  NeoCard(
                    margin: EdgeInsets.zero,
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final q in _quickTemplates) ...[
                          _QuickRow(
                            icon: q.icon,
                            title: q.title,
                            trailing: formatDuration(
                              Duration(minutes: q.minutes),
                            ),
                            onTap: () => showTodoEditor(
                              context,
                              initialTitle: q.title,
                              initialEstimate: q.minutes,
                            ),
                          ),
                          Divider(height: 1, indent: 50, color: neo.grid),
                        ],
                        _QuickRow(
                          icon: Icons.add_rounded,
                          title: 'その他のタスク',
                          onTap: () => showTodoEditor(context),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: 'タスクを追加',
        onPressed: () => showTodoEditor(context),
        child: const Icon(Icons.add_rounded),
      ),
    );
  }
}

class _QuickRow extends StatelessWidget {
  const _QuickRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: neo.subtle),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(color: neo.ink, fontWeight: FontWeight.w500),
              ),
            ),
            if (trailing != null)
              Text(
                trailing!,
                style: TextStyle(color: neo.subtle, fontSize: 12),
              ),
          ],
        ),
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

    // 1件ずつ白いカードにする
    return NeoCard(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
      onTap: () => showTodoEditor(context, todo: todo),
      child: Row(
        children: [
          RoundCheck(
            value: todo.done,
            onChanged: (v) => _setDone(context, ref, v),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  todo.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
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
