import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../data/change_set.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

/// ToDoの作成・編集シート。見積もり時間の入力を必須にしているのは、
/// 「どれだけ時間がかかるか」が分からないと予定に置けないため。
Future<void> showTodoEditor(
  BuildContext context, {
  Todo? todo,
  String? initialTitle,
  int? initialEstimate,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _TodoEditor(
      todo: todo,
      initialTitle: initialTitle,
      initialEstimate: initialEstimate,
    ),
  );
}

class _TodoEditor extends ConsumerStatefulWidget {
  const _TodoEditor({this.todo, this.initialTitle, this.initialEstimate});
  final Todo? todo;
  final String? initialTitle;
  final int? initialEstimate;

  @override
  ConsumerState<_TodoEditor> createState() => _TodoEditorState();
}

class _TodoEditorState extends ConsumerState<_TodoEditor> {
  static const _presets = [10, 15, 30, 45, 60, 90, 120];

  late final TextEditingController _title;
  late int _estimate;
  late int _priority;
  DateTime? _due;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(
      text: widget.todo?.title ?? widget.initialTitle ?? '',
    );
    _estimate = widget.todo?.estimateMin ?? widget.initialEstimate ?? 30;
    _priority = widget.todo?.priority ?? 1;
    _due = widget.todo?.due;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final existing = widget.todo;
    final todo = existing == null
        ? Todo(
            id: ref.read(idGeneratorProvider)(),
            title: title,
            estimateMin: _estimate,
            due: _due,
            priority: _priority,
            createdAt: ref.read(clockProvider)(),
          )
        : existing.copyWith(
            title: title,
            estimateMin: _estimate,
            due: _due,
            priority: _priority,
            clearDue: _due == null,
          );
    final done = applyWithUndo(
      context,
      ref,
      ChangeSet(upsertTodos: [todo]),
      existing == null ? 'タスク「$title」を追加しました' : '「$title」を更新しました',
    );
    Navigator.pop(context);
    await done;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _title,
            autofocus: widget.todo == null,
            decoration: const InputDecoration(
              labelText: 'やること',
              hintText: '例：メール返信、レポート作成、PCR実験',
            ),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          Text('かかりそうな時間', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in _presets)
                ChoiceChip(
                  label: Text(formatDuration(Duration(minutes: m))),
                  selected: _estimate == m,
                  onSelected: (_) => setState(() => _estimate = m),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('低')),
                    ButtonSegment(value: 1, label: Text('中')),
                    ButtonSegment(value: 2, label: Text('高')),
                  ],
                  selected: {_priority},
                  onSelectionChanged: (s) =>
                      setState(() => _priority = s.first),
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () async {
                  final now = ref.read(clockProvider)();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _due ?? now,
                    firstDate: dateOnly(now)
                        .subtract(const Duration(days: 365)),
                    lastDate: DateTime(2100),
                  );
                  if (d != null && mounted) {
                    setState(
                      () => _due = DateTime(d.year, d.month, d.day, 23, 59),
                    );
                  }
                },
                onLongPress: () => setState(() => _due = null),
                icon: const Icon(Icons.flag_outlined),
                label: Text(_due == null ? '期限なし' : formatDay(_due!)),
              ),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _save,
            child: Text(widget.todo == null ? 'タスクを追加' : '保存'),
          ),
        ],
      ),
    );
  }
}
