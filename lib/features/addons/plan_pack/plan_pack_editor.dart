import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import 'plan_pack_addon.dart';

/// 予定パックの作成・編集画面。
class PlanPackEditor extends ConsumerStatefulWidget {
  const PlanPackEditor({super.key, this.pack});
  final PlanPack? pack;

  @override
  ConsumerState<PlanPackEditor> createState() => _PlanPackEditorState();
}

class _PlanPackEditorState extends ConsumerState<PlanPackEditor> {
  late final TextEditingController _name;
  late List<TemplateItem> _items;

  /// 行ごとの安定したキー（編集中にフォーカスが外れないように）。
  late List<Key> _keys;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.pack?.name ?? '');
    _items = [
      ...(widget.pack?.items ??
          const [TemplateItem(title: '', offsetMin: 0, durationMin: 30)]),
    ];
    _keys = [for (final _ in _items) UniqueKey()];
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _addAfterLast() {
    final end = _items.isEmpty
        ? 0
        : _items
              .map((i) => i.offsetMin + i.durationMin)
              .reduce((a, b) => a > b ? a : b);
    setState(() {
      _items.add(TemplateItem(title: '', offsetMin: end, durationMin: 30));
      _keys.add(UniqueKey());
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim().isEmpty ? '無題のパック' : _name.text.trim();
    final items = [
      for (final i in _items)
        if (i.title.trim().isNotEmpty) i.copyWith(title: i.title.trim()),
    ]..sort((a, b) => a.offsetMin.compareTo(b.offsetMin));
    final pack =
        (widget.pack ??
                PlanPack(
                  id: ref.read(idGeneratorProvider)(),
                  name: name,
                  items: const [],
                ))
            .copyWith(name: name, items: items);
    await ref.read(repositoryProvider).savePlanPack(pack);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.pack == null ? '予定パックを作る' : '予定パックを編集'),
        actions: [TextButton(onPressed: _save, child: const Text('保存'))],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'パックの名前',
              hintText: '例：実験の日、出張準備、週次レポート',
            ),
          ),
          const SizedBox(height: 16),
          PackPreview(items: _items.where((i) => i.durationMin > 0).toList()),
          const SizedBox(height: 8),
          Text(
            '開始時刻は「パックを登録した時刻から何分後か」で指定します。',
            style: TextStyle(fontSize: 12, color: neo.subtle),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _items.length; i++)
            _ItemRow(
              key: _keys[i],
              item: _items[i],
              onChanged: (v) => setState(() => _items[i] = v),
              onDelete: () => setState(() {
                _items.removeAt(i);
                _keys.removeAt(i);
              }),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _addAfterLast,
            icon: const Icon(Icons.add_rounded),
            label: const Text('予定を追加（直前の後ろに）'),
          ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatefulWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.onChanged,
    required this.onDelete,
  });

  final TemplateItem item;
  final ValueChanged<TemplateItem> onChanged;
  final VoidCallback onDelete;

  @override
  State<_ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<_ItemRow> {
  late final _title = TextEditingController(text: widget.item.title);
  late TemplateItem _item = widget.item;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _update(TemplateItem v) {
    _item = v;
    widget.onChanged(v);
  }

  Future<int?> _pickMinutes(String title, int current, List<int> options) {
    return showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final m in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, m),
              child: Text(
                m == current
                    ? '✓ ${formatDuration(Duration(minutes: m))}'
                    : formatDuration(Duration(minutes: m)),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final fixed = _item.kind == BlockKind.fixed;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _title,
                    decoration: const InputDecoration(
                      hintText: '予定の名前',
                      border: InputBorder.none,
                    ),
                    onChanged: (v) => _update(_item.copyWith(title: v)),
                  ),
                ),
                IconButton(
                  tooltip: fixed ? 'ずらせない' : 'ずらせる',
                  icon: Icon(
                    fixed ? Icons.lock_rounded : Icons.waves_rounded,
                    color: fixed ? neo.fixed : neo.subtle,
                  ),
                  onPressed: () => setState(
                    () => _update(
                      _item.copyWith(
                        kind: fixed ? BlockKind.flex : BlockKind.fixed,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: widget.onDelete,
                ),
              ],
            ),
            Row(
              children: [
                ActionChip(
                  avatar: const Icon(Icons.schedule_rounded, size: 16),
                  label: Text(
                    '開始 +${formatDuration(Duration(minutes: _item.offsetMin))}',
                  ),
                  onPressed: () async {
                    final m = await _pickMinutes(
                      '開始（登録時刻から）',
                      _item.offsetMin,
                      [
                        for (var x = 0; x <= 8 * 60; x += 15) x,
                        for (var x = 9 * 60; x <= 72 * 60; x += 60) x,
                      ],
                    );
                    if (m != null && mounted) {
                      setState(() => _update(_item.copyWith(offsetMin: m)));
                    }
                  },
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.timelapse_rounded, size: 16),
                  label: Text(
                    formatDuration(Duration(minutes: _item.durationMin)),
                  ),
                  onPressed: () async {
                    final m = await _pickMinutes(
                      '長さ',
                      _item.durationMin,
                      const [5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240],
                    );
                    if (m != null && mounted) {
                      setState(() => _update(_item.copyWith(durationMin: m)));
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
