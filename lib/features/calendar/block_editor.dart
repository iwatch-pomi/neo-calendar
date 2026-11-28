import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../data/change_set.dart';
import '../../data/models.dart';
import 'calendar_actions.dart';

/// 予定の作成・編集シート。[block] が null なら新規作成。
Future<void> showBlockEditor(
  BuildContext context, {
  Block? block,
  DateTime? initialStart,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _BlockEditor(block: block, initialStart: initialStart),
  );
}

class _BlockEditor extends ConsumerStatefulWidget {
  const _BlockEditor({this.block, this.initialStart});
  final Block? block;
  final DateTime? initialStart;

  @override
  ConsumerState<_BlockEditor> createState() => _BlockEditorState();
}

class _BlockEditorState extends ConsumerState<_BlockEditor> {
  late final TextEditingController _title;
  late final TextEditingController _note;
  late DateTime _start;
  late DateTime _end;
  late BlockKind _kind;
  int? _color;

  bool get _isNew => widget.block == null;

  @override
  void initState() {
    super.initState();
    final b = widget.block;
    _title = TextEditingController(text: b?.title ?? '');
    _note = TextEditingController(text: b?.note ?? '');
    _start = b?.start ?? widget.initialStart ?? ceilTo(DateTime.now());
    _end = b?.end ?? _start.add(const Duration(minutes: 30));
    _kind = b?.kind ?? BlockKind.flex;
    _color = b?.colorValue;
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d == null) return;
    final len = _end.difference(_start);
    setState(() {
      _start = DateTime(d.year, d.month, d.day, _start.hour, _start.minute);
      _end = _start.add(len);
    });
  }

  Future<void> _pickTime({required bool start}) async {
    final base = start ? _start : _end;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (t == null) return;
    setState(() {
      if (start) {
        final len = _end.difference(_start);
        _start = DateTime(
          _start.year,
          _start.month,
          _start.day,
          t.hour,
          t.minute,
        );
        _end = _start.add(len);
      } else {
        var e = DateTime(
          _start.year,
          _start.month,
          _start.day,
          t.hour,
          t.minute,
        );
        if (!e.isAfter(_start)) e = e.add(const Duration(days: 1));
        _end = e;
      }
    });
  }

  Future<void> _save() async {
    final actions = ref.read(calendarActionsProvider);
    final title = _title.text.trim().isEmpty ? '無題の予定' : _title.text.trim();
    final block =
        (widget.block ??
                Block(
                  id: actions.newId(),
                  title: title,
                  start: _start,
                  end: _end,
                ))
            .copyWith(
              title: title,
              start: _start,
              end: _end,
              kind: _kind,
              colorValue: _color,
              note: _note.text,
            );
    final done = applyWithUndo(
      context,
      ref,
      ChangeSet(upsertBlocks: [block]),
      _isNew ? '「$title」を追加しました' : '「$title」を更新しました',
    );
    Navigator.pop(context);
    await done;
  }

  Future<void> _run(Future<ChangeSet> Function() build, String message) async {
    final changes = await build();
    if (!mounted) return;
    final done = applyWithUndo(context, ref, changes, message);
    Navigator.pop(context);
    await done;
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final b = widget.block;
    final actions = ref.read(calendarActionsProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              autofocus: _isNew,
              decoration: const InputDecoration(labelText: 'タイトル'),
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: 16),
            SegmentedButton<BlockKind>(
              segments: const [
                ButtonSegment(
                  value: BlockKind.fixed,
                  icon: Icon(Icons.lock_rounded),
                  label: Text('ずらせない'),
                ),
                ButtonSegment(
                  value: BlockKind.flex,
                  icon: Icon(Icons.waves_rounded),
                  label: Text('ずらせる'),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 6),
            Text(
              _kind == BlockKind.fixed
                  ? '会議・授業など。一括ずらしでも動かず、赤枠で表示されます。'
                  : 'メール返信・レポート・実験など。押したときにまとめて後ろへずらせます。',
              style: TextStyle(fontSize: 12, color: neo.subtle),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event_rounded),
                    label: Text(formatDay(_start)),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => _pickTime(start: true),
                  child: Text(hm(_start)),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Text('–'),
                ),
                OutlinedButton(
                  onPressed: () => _pickTime(start: false),
                  child: Text(hm(_end)),
                ),
              ],
            ),
            if (_kind == BlockKind.flex) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: [
                  for (final c in neo.flexPalette)
                    GestureDetector(
                      onTap: () => setState(() => _color = c.toARGB32()),
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: c,
                        child:
                            (_color ?? neo.flexPalette.first.toARGB32()) ==
                                c.toARGB32()
                            ? const Icon(
                                Icons.check,
                                size: 16,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'メモ'),
              maxLines: 2,
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: Text(_isNew ? '追加' : '保存')),
            if (b != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () => _run(
                      () => actions.setDone(b, !b.isDone),
                      b.isDone ? '未完了に戻しました' : '完了にしました',
                    ),
                    icon: Icon(
                      b.isDone ? Icons.undo_rounded : Icons.check_rounded,
                    ),
                    label: Text(b.isDone ? '未完了に戻す' : '完了'),
                  ),
                  if (b.isFlex)
                    TextButton.icon(
                      onPressed: () => _run(
                        () => actions.returnToInbox(b),
                        '「${b.title}」を受信箱へ戻しました',
                      ),
                      icon: const Icon(Icons.inbox_rounded),
                      label: const Text('受信箱へ戻す'),
                    ),
                  TextButton.icon(
                    onPressed: () => _run(
                      () => actions.deleteBlock(b),
                      '「${b.title}」を削除しました',
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('削除'),
                    style: TextButton.styleFrom(foregroundColor: neo.fixed),
                  ),
                ],
              ),
              if (b.groupId != null) ...[
                const Divider(height: 24),
                Text(
                  'まとめて登録された予定のグループ',
                  style: TextStyle(fontSize: 12, color: neo.subtle),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final (label, delta) in const [
                      ('−1日', Duration(days: -1)),
                      ('+15分', Duration(minutes: 15)),
                      ('+1時間', Duration(hours: 1)),
                      ('+1日', Duration(days: 1)),
                    ])
                      ActionChip(
                        label: Text('全体を$label'),
                        onPressed: () => _run(
                          () => actions.moveGroup(b.groupId!, delta),
                          'グループ全体を$labelずらしました',
                        ),
                      ),
                    ActionChip(
                      avatar: Icon(
                        Icons.delete_sweep_rounded,
                        size: 18,
                        color: neo.fixed,
                      ),
                      label: const Text('グループを削除'),
                      onPressed: () => _run(
                        () => actions.deleteGroup(b.groupId!),
                        'グループの予定をまとめて削除しました',
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
