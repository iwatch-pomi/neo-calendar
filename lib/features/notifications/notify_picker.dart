import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'notification_settings.dart';

/// 通知のタイミングを1つ選ぶシート。選ばなければ null。
Future<int?> showOffsetPicker(
  BuildContext context, {
  required List<int> selected,
}) => showModalBottomSheet<int>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => OffsetPicker(selected: selected),
);

/// 「10分前・1時間前」のような、タイミングの並びの表示。
String offsetsLabel(List<int> offsets) =>
    offsets.isEmpty ? '通知しない' : offsets.map(offsetLabel).join('・');

/// 予定（ルーティン）の編集画面の「通知」の行。
///
/// [value] が null なら「いつもどおり」（予定の種類ごとの設定）、空なら通知しない。
class EventNotifyTile extends ConsumerWidget {
  const EventNotifyTile({
    super.key,
    required this.value,
    required this.category,
    required this.onChanged,
  });

  final List<int>? value;
  final NotifyCategory category;
  final ValueChanged<List<int>?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final settings = ref.watch(notificationSettingsProvider);
    final usual = settings.of(category);
    final usualLabel = usual.active ? offsetsLabel(usual.offsets) : '通知しない';
    final own = value;
    final summary = own == null
        ? 'いつもどおり（$usualLabel）'
        : own.isEmpty
        ? 'この予定は通知しない'
        : 'この予定だけ：${offsetsLabel(own)}';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('event-notify'),
        borderRadius: BorderRadius.circular(neo.r(12)),
        onTap: () async {
          final picked = await showModalBottomSheet<_Choice>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            useSafeArea: true,
            builder: (_) => _EventNotifySheet(
              value: own,
              category: category,
              usualLabel: usualLabel,
            ),
          );
          if (picked != null) onChanged(picked.offsets);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(
            children: [
              Icon(
                own != null && own.isEmpty
                    ? Icons.notifications_off_outlined
                    : Icons.notifications_none_rounded,
                size: 20,
                color: own == null ? neo.subtle : neo.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('通知', style: TextStyle(color: neo.ink, fontSize: 14)),
                    Text(
                      summary,
                      style: TextStyle(color: neo.subtle, fontSize: 12),
                    ),
                    if (!settings.enabled)
                      Text(
                        '通知はオフです（設定の「予定の通知」でオンにすると届きます）',
                        style: TextStyle(color: neo.fixed, fontSize: 11),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: neo.subtle),
            ],
          ),
        ),
      ),
    );
  }
}

/// シートの結果（null の offsets は「いつもどおり」）。
class _Choice {
  const _Choice(this.offsets);
  final List<int>? offsets;
}

enum _Mode { usual, custom, off }

class _EventNotifySheet extends StatefulWidget {
  const _EventNotifySheet({
    required this.value,
    required this.category,
    required this.usualLabel,
  });

  final List<int>? value;
  final NotifyCategory category;
  final String usualLabel;

  @override
  State<_EventNotifySheet> createState() => _EventNotifySheetState();
}

class _EventNotifySheetState extends State<_EventNotifySheet> {
  late _Mode _mode;
  late List<int> _offsets;

  @override
  void initState() {
    super.initState();
    final v = widget.value;
    _mode = v == null
        ? _Mode.usual
        : v.isEmpty
        ? _Mode.off
        : _Mode.custom;
    _offsets = v == null || v.isEmpty ? const [] : normalizeOffsets(v);
  }

  Future<void> _add() async {
    final m = await showOffsetPicker(context, selected: _offsets);
    if (m == null || !mounted) return;
    setState(() => _offsets = normalizeOffsets([..._offsets, m]));
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final canSave = _mode != _Mode.custom || _offsets.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'この予定の通知',
            style: TextStyle(
              color: neo.ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          RadioGroup<_Mode>(
            groupValue: _mode,
            onChanged: (m) => setState(() {
              _mode = m!;
              if (m == _Mode.custom && _offsets.isEmpty) {
                _offsets = normalizeOffsets([10]);
              }
            }),
            child: Column(
              children: [
                RadioListTile<_Mode>(
                  key: const ValueKey('event-notify-usual'),
                  contentPadding: EdgeInsets.zero,
                  value: _Mode.usual,
                  title: const Text('いつもどおり'),
                  subtitle: Text(
                    '「${widget.category.label}」の設定：${widget.usualLabel}',
                  ),
                ),
                RadioListTile<_Mode>(
                  key: const ValueKey('event-notify-custom'),
                  contentPadding: EdgeInsets.zero,
                  value: _Mode.custom,
                  title: const Text('この予定だけ決める'),
                ),
                if (_mode == _Mode.custom)
                  Padding(
                    padding: const EdgeInsets.only(left: 48, bottom: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final o in _offsets)
                            InputChip(
                              key: ValueKey('event-notify-$o'),
                              label: Text(offsetLabel(o)),
                              onDeleted: () => setState(
                                () => _offsets = [
                                  for (final x in _offsets)
                                    if (x != o) x,
                                ],
                              ),
                            ),
                          if (_offsets.length < maxOffsetsPerCategory)
                            ActionChip(
                              key: const ValueKey('event-notify-add'),
                              avatar: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('追加'),
                              onPressed: _add,
                            ),
                        ],
                      ),
                    ),
                  ),
                RadioListTile<_Mode>(
                  key: const ValueKey('event-notify-off'),
                  contentPadding: EdgeInsets.zero,
                  value: _Mode.off,
                  title: const Text('この予定は通知しない'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('event-notify-done'),
              onPressed: canSave
                  ? () => Navigator.pop(
                      context,
                      _Choice(switch (_mode) {
                        _Mode.usual => null,
                        _Mode.off => const [],
                        _Mode.custom => _offsets,
                      }),
                    )
                  : null,
              child: const Text('決定'),
            ),
          ),
        ],
      ),
    );
  }
}

/// 通知のタイミングを選ぶ（よく使う時間・自分で入力）。
class OffsetPicker extends StatefulWidget {
  const OffsetPicker({super.key, required this.selected});
  final List<int> selected;

  @override
  State<OffsetPicker> createState() => _OffsetPickerState();
}

enum _Unit {
  minute('分前', 1),
  hour('時間前', 60),
  day('日前', 1440);

  const _Unit(this.label, this.factor);
  final String label;
  final int factor;
}

class _OffsetPickerState extends State<OffsetPicker> {
  final _amount = TextEditingController();
  _Unit _unit = _Unit.minute;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  int? get _custom {
    final n = int.tryParse(_amount.text);
    if (n == null || n <= 0) return null;
    final m = n * _unit.factor;
    return m <= maxOffsetMinutes ? m : null;
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final custom = _custom;
    final taken = custom != null && widget.selected.contains(custom);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'いつ通知する？',
            style: TextStyle(
              color: neo.ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in notifyOffsetPresets)
                ChoiceChip(
                  key: ValueKey('notify-preset-$o'),
                  label: Text(offsetLabel(o)),
                  selected: widget.selected.contains(o),
                  onSelected: widget.selected.contains(o)
                      ? null
                      : (_) => Navigator.pop(context, o),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text('自分で入力', style: TextStyle(color: neo.subtle, fontSize: 12)),
          const SizedBox(height: 6),
          Row(
            children: [
              SizedBox(
                width: 80,
                child: TextField(
                  key: const ValueKey('notify-custom-amount'),
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  textAlign: TextAlign.center,
                  decoration: const InputDecoration(hintText: '45'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SegmentedButton<_Unit>(
                  showSelectedIcon: false,
                  segments: [
                    for (final u in _Unit.values)
                      ButtonSegment(value: u, label: Text(u.label)),
                  ],
                  selected: {_unit},
                  onSelectionChanged: (v) => setState(() => _unit = v.single),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_amount.text.isNotEmpty && custom == null)
            Text(
              '7日前までにしてください',
              style: TextStyle(color: neo.fixed, fontSize: 12),
            ),
          if (taken)
            Text(
              'すでに追加しています',
              style: TextStyle(color: neo.subtle, fontSize: 12),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('notify-custom-add'),
              onPressed: custom == null || taken
                  ? null
                  : () => Navigator.pop(context, custom),
              child: Text(
                custom == null ? '追加' : '「${offsetLabel(custom)}」を追加',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
