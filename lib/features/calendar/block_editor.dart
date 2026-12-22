import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/event_tint.dart';
import '../../core/theme.dart';
import '../../core/tint_picker.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../data/change_set.dart';
import '../../data/models.dart';
import '../addons/google_calendar/google_calendar_controller.dart';
import '../addons/google_calendar/google_calendar_sync.dart';
import '../addons/routine/routine_addon.dart';
import '../addons/routine/routine_logic.dart';
import '../notifications/notification_settings.dart';
import '../notifications/notify_picker.dart';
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

  /// 予定の色（濃さは、色を変えてもそのまま残す）。
  late EventTint _tint;
  late TintStrength _strength;

  /// この予定だけの通知（null ならいつもどおり）。
  List<int>? _notify;

  bool get _isNew => widget.block == null;

  /// 通知の種類（ずらせる／ずらせないを切り替えると変わる）。
  NotifyCategory get _notifyCategory => notifyCategoryOf(
    (widget.block ?? Block(id: '', title: '', start: _start, end: _end))
        .copyWith(kind: _kind),
  );

  @override
  void initState() {
    super.initState();
    final b = widget.block;
    _title = TextEditingController(text: b?.title ?? '');
    _note = TextEditingController(text: b?.note ?? '');
    _start = b?.start ?? widget.initialStart ?? ceilTo(DateTime.now());
    _end = b?.end ?? _start.add(const Duration(minutes: 30));
    _kind = b?.kind ?? BlockKind.flex;
    final tint = BlockTint.decode(b?.colorValue);
    _tint = tint?.tint ?? EventTint.standard;
    _strength = tint?.strength ?? TintStrength.normal;
    _notify = b?.notifyOffsets;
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
    if (d == null || !mounted) return;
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
    if (t == null || !mounted) return;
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

  /// 「見るだけ」の Google の予定：タイトル・日時・メモは変えられない（完了と通知だけ）。
  /// ルーティンの予定の色は、ルーティンの設定で決まる（1件だけ変えても戻ってしまう）。
  bool get _tintEditable => widget.block?.addonId != routineAddonId;

  int? get _colorValue => BlockTint(_tint, _strength).value;

  bool get _locked {
    final b = widget.block;
    return b != null && ref.read(blockLockedProvider)(b);
  }

  Future<void> _save() async {
    final actions = ref.read(calendarActionsProvider);
    if (_locked) {
      final b = widget.block!;
      final done = applyWithUndo(
        context,
        ref,
        ChangeSet(
          upsertBlocks: [
            b.copyWith(
              notifyOffsets: _notify,
              clearNotifyOffsets: _notify == null,
              colorValue: _colorValue,
              clearColorValue: _colorValue == null,
            ),
          ],
        ),
        '「${b.title}」を更新しました',
      );
      Navigator.pop(context);
      await done;
      return;
    }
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
              note: _note.text,
              notifyOffsets: _notify,
              clearNotifyOffsets: _notify == null,
              colorValue: _tintEditable ? _colorValue : null,
              clearColorValue: _tintEditable && _colorValue == null,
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

  Future<bool> _confirmGoogleDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('予定を削除しますか？'),
        content: const Text(googleDeleteWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除する'),
          ),
        ],
      ),
    );
    return ok == true && mounted;
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final b = widget.block;
    final actions = ref.read(calendarActionsProvider);
    final locked = b != null && ref.watch(blockLockedProvider)(b);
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
              enabled: !locked,
              decoration: const InputDecoration(labelText: 'タイトル'),
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: 16),
            // Googleから取り込んだ予定は「ずらせない予定」のまま（種類は変えない）
            if (b != null && isImportedFromGoogle(b))
              const GoogleEventLabel()
            else ...[
              if (b?.isExternal ?? false) ...[
                const GoogleEventLabel(added: true),
                const SizedBox(height: 12),
              ],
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
                    ? '会議・授業など。一括ずらしでも動かず、白い枠で表示されます。'
                    : 'メール返信・レポート・実験など。押したときにまとめて後ろへずらせます。',
                style: TextStyle(fontSize: 12, color: neo.subtle),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: locked ? null : _pickDate,
                    icon: const Icon(Icons.event_rounded),
                    label: Text(formatDay(_start)),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: locked ? null : () => _pickTime(start: true),
                  child: Text(hm(_start)),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Text('–'),
                ),
                OutlinedButton(
                  onPressed: locked ? null : () => _pickTime(start: false),
                  child: Text(hm(_end)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _note,
              enabled: !locked,
              decoration: const InputDecoration(labelText: 'メモ'),
              maxLines: 2,
            ),
            if (_tintEditable) ...[
              const SizedBox(height: 14),
              EventTintPicker(
                value: _tint,
                onChanged: (t) => setState(() => _tint = t),
              ),
            ],
            const SizedBox(height: 4),
            EventNotifyTile(
              value: _notify,
              category: _notifyCategory,
              onChanged: (v) => setState(() => _notify = v),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _save,
              child: Text(
                _isNew
                    ? '追加'
                    : locked
                    ? '通知を保存'
                    : '保存',
              ),
            ),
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
                        '「${b.title}」をタスクに戻しました',
                      ),
                      icon: const Icon(Icons.inbox_rounded),
                      label: const Text('タスクに戻す'),
                    ),
                  if (!locked)
                    TextButton.icon(
                      onPressed: () async {
                        if (b.isExternal && !await _confirmGoogleDelete()) {
                          return;
                        }
                        await _run(
                          () => actions.deleteBlock(b),
                          '「${b.title}」を削除しました',
                        );
                      },
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('削除'),
                      style: TextButton.styleFrom(foregroundColor: neo.fixed),
                    ),
                ],
              ),
              if (b.addonId == routineAddonId) ...[
                const Divider(height: 24),
                _RoutineInfo(block: b),
              ] else if (b.groupId != null) ...[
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

/// ルーティンが作った予定の説明と、ルーティンの編集への入口。
class _RoutineInfo extends ConsumerWidget {
  const _RoutineInfo({required this.block});
  final Block block;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final routine = ref
        .watch(routinesProvider)
        .where((r) => r.groupId == block.groupId)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          routine == null
              ? '削除したルーティンで作られた予定です。'
              : '毎週のルーティン「${routine.title}」'
                    '（${weekdaysLabel(routine.weekdays)} '
                    '${minutesRange(routine.startMin, routine.endMin)}）の予定です。'
                    'ここでの変更・削除はこの日だけに反映されます。',
          style: TextStyle(fontSize: 12, color: neo.subtle, height: 1.5),
        ),
        if (routine != null)
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              onPressed: () {
                final navigator = Navigator.of(context)..pop();
                navigator.push(routineEditorRoute(routine: routine));
              },
              icon: const Icon(Icons.event_repeat_rounded),
              label: const Text('ルーティンを編集'),
            ),
          ),
      ],
    );
  }
}
