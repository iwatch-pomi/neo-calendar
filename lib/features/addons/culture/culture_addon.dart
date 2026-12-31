import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../core/widgets.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import '../../calendar/calendar_actions.dart';
import '../addon.dart';
import 'culture_logic.dart';

/// 微生物実験の培養管理：継代の系統（ツリー）と、次回継代の予定を管理する。
class CultureAddon extends CalendarAddon {
  const CultureAddon();

  static const addonId = cultureAddonId;

  @override
  String get id => addonId;
  @override
  String get name => '微生物実験の培養管理';

  @override
  String get tabLabel => '培養管理';
  @override
  String get whereToUse => '「開く」か、ホームの＋の「培養を開始」から使えます';
  @override
  String get tagline => '継代の系統と次回継代を管理';
  @override
  String get description =>
      '元株から継代した培養をツリーで記録します。'
      '培養中の培養は「開始日＋継代間隔」で次回継代予定を出し、'
      'カレンダーに「ずらせない予定」として自動で入れます。';
  @override
  IconData get icon => Icons.science_outlined;
  @override
  Color get color => NeoColors.light.primary;
  @override
  List<AddonPreview> get previews => const [
    AddonPreview(
      'assets/addon_previews/culture_1.webp',
      '継代の系統をツリーで管理。次回の継代はずらせない予定として入ります',
    ),
  ];

  @override
  Widget buildHome(BuildContext context) => const CultureHomeScreen();

  @override
  List<QuickAction> quickActions() => [
    QuickAction(
      label: '培養を開始',
      icon: icon,
      run: (context, ref, at) => startCultureLine(context, ref, at),
    ),
  ];
}

/// 系統を保存し、カレンダーの継代予定を合わせる。
Future<void> saveCultureLine(WidgetRef ref, CultureLine line) async {
  final repo = ref.read(repositoryProvider);
  final actions = ref.read(calendarActionsProvider);
  await repo.saveCulture(line);
  final existing = await repo.getGroup(line.groupId);
  final changes = syncPassageBlocks(line, existing);
  if (!changes.isEmpty) await actions.apply(changes);
}

Future<void> deleteCultureLine(WidgetRef ref, CultureLine line) async {
  final repo = ref.read(repositoryProvider);
  final actions = ref.read(calendarActionsProvider);
  final existing = await repo.getGroup(line.groupId);
  final changes = syncPassageBlocks(null, existing);
  if (!changes.isEmpty) await actions.apply(changes);
  await repo.deleteCulture(line.id);
}

/// 新しい系統を作る。
Future<void> startCultureLine(
  BuildContext context,
  WidgetRef ref,
  DateTime initial,
) async {
  final input = await showModalBottomSheet<_NewLineInput>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _NewLineSheet(initial: initial),
  );
  if (input == null || !context.mounted) return;
  final newId = ref.read(idGeneratorProvider);
  final line = newCultureLine(
    id: newId(),
    nodeId: newId(),
    name: input.name,
    firstNodeName: input.firstNodeName,
    vessel: input.vessel,
    startedAt: input.start,
    intervalDays: input.intervalDays,
  );
  await saveCultureLine(ref, line);
  if (context.mounted) {
    showMessage(context, '「${line.name}」を始めました。次回継代をカレンダーに入れました');
  }
}

String _date(DateTime d) => '${d.month}/${d.day}（${formatWeekday(d)}）';
String _dateTime(DateTime d) => '${_date(d)} ${hm(d)}';

// ───────────────────────── 系統の一覧 ─────────────────────────

class CultureHomeScreen extends ConsumerWidget {
  const CultureHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final lines = [...?ref.watch(culturesProvider).value]
      ..sort((a, b) {
        if (a.finished != b.finished) return a.finished ? 1 : -1;
        return b.createdAt.compareTo(a.createdAt);
      });
    final now = ref.watch(clockProvider)();

    return Scaffold(
      appBar: AppBar(title: const Text('継代培養')),
      body: lines.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'まだ培養がありません。\n右下の「新しい培養」から元株を登録してください。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: neo.subtle, height: 1.6),
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
              children: [
                for (final line in lines)
                  NeoCard(
                    padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CultureLineScreen(lineId: line.id),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.science_outlined,
                          size: 30,
                          color: line.finished ? neo.subtle : neo.primary,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                line.name,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: neo.ink,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                line.finished
                                    ? '終了 · 培養 ${line.nodes.length}本'
                                    : '培養中 ${line.activeNodes.length}本'
                                          '${line.nextPassageAt == null ? '' : ' · 次回継代 ${_dateTime(line.nextPassageAt!)}'}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color:
                                      line.nextPassageAt != null &&
                                          line.nextPassageAt!.isBefore(now)
                                      ? const Color(0xFFD93025)
                                      : neo.subtle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: neo.subtle),
                      ],
                    ),
                  ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () =>
            startCultureLine(context, ref, ceilTo(now, minutes: 15)),
        icon: const Icon(Icons.add_rounded),
        label: const Text('新しい培養'),
      ),
    );
  }
}

// ───────────────────────── 系統の画面（ツリー） ─────────────────────────

class CultureLineScreen extends ConsumerStatefulWidget {
  const CultureLineScreen({super.key, required this.lineId});
  final String lineId;

  @override
  ConsumerState<CultureLineScreen> createState() => _CultureLineScreenState();
}

class _CultureLineScreenState extends ConsumerState<CultureLineScreen> {
  String? _selectedId;

  CultureNode? _defaultSelection(CultureLine line) {
    final active = line.activeNodes
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return active.firstOrNull ?? line.roots.firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final line = ref
        .watch(culturesProvider)
        .value
        ?.where((l) => l.id == widget.lineId)
        .firstOrNull;
    if (line == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text('この培養は削除されました', style: TextStyle(color: neo.subtle)),
        ),
      );
    }
    final selected = line.node(_selectedId) ?? _defaultSelection(line);

    return Scaffold(
      appBar: AppBar(
        title: Text(line.name),
        actions: [
          IconButton(
            key: const ValueKey('culture-menu'),
            tooltip: '追加・編集',
            iconSize: 28,
            color: neo.primary,
            icon: const Icon(Icons.add_circle_outline_rounded),
            onPressed: () => _openMenu(line, selected),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          if (selected != null) _SummaryCard(node: selected, line: line),
          if (line.finished)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'この系統は終了しています（継代予定はカレンダーに入りません）',
                style: TextStyle(color: neo.subtle, fontSize: 12),
              ),
            ),
          const SizedBox(height: 20),
          CultureTree(
            line: line,
            selectedId: selected?.id,
            onSelect: (n) => setState(() => _selectedId = n.id),
          ),
          const SizedBox(height: 24),
          if (selected != null)
            _DetailCard(
              node: selected,
              onPassage: () => _passage(line, selected),
              onChange: (n) => saveCultureLine(ref, updateNode(line, n)),
              onDelete: () => _deleteNode(line, selected),
            ),
        ],
      ),
    );
  }

  Future<void> _passage(CultureLine line, CultureNode parent) async {
    final now = ref.read(clockProvider)();
    final input = await showModalBottomSheet<_PassageInput>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _PassageSheet(
        line: line,
        parent: parent,
        initial: ceilTo(now, minutes: 5),
      ),
    );
    if (input == null || !mounted) return;
    final next = passage(
      line,
      parent.id,
      children: input.children,
      at: input.at,
      newId: ref.read(idGeneratorProvider),
    );
    await saveCultureLine(ref, next);
    if (!mounted) return;
    final firstChild = next.children(parent.id).lastOrNull;
    setState(() => _selectedId = firstChild?.id);
    showMessage(
      context,
      '${parent.name}を${input.children.length}本に継代しました。次回継代をカレンダーに入れました',
    );
  }

  Future<void> _deleteNode(CultureLine line, CultureNode node) async {
    final descendants =
        line.nodes.length - removeNode(line, node.id).nodes.length - 1;
    final ok = await _confirm(
      '「${node.name}」を削除しますか？',
      descendants > 0
          ? 'この培養から継代した$descendants本の培養も一緒に削除されます。'
          : 'この培養の記録と継代予定が削除されます。',
    );
    if (!ok || !mounted) return;
    setState(() => _selectedId = node.parentId);
    await saveCultureLine(ref, removeNode(line, node.id));
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFD93025),
            ),
            child: const Text('削除する'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  /// 右上の＋：継代・元株の追加と、系統の編集をまとめて出す。
  Future<void> _openMenu(CultureLine line, CultureNode? selected) async {
    final neo = context.neo;
    const danger = Color(0xFFD93025);
    final canPassage = selected != null && selected.isActive && !line.finished;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canPassage)
              ListTile(
                key: const ValueKey('culture-menu-passage'),
                leading: Icon(Icons.call_split_rounded, color: neo.primary),
                title: Text('「${selected.name}」を継代する'),
                subtitle: const Text('選んでいる培養から、新しい培養を作ります'),
                onTap: () => Navigator.pop(context, 'passage'),
              ),
            ListTile(
              key: const ValueKey('culture-menu-root'),
              leading: Icon(
                Icons.add_circle_outline_rounded,
                color: neo.primary,
              ),
              title: const Text('元株を追加'),
              subtitle: const Text('ツリーの一番上に、新しい培養を追加します'),
              onTap: () => Navigator.pop(context, 'root'),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('名前を変更'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: Icon(
                line.finished
                    ? Icons.play_circle_outline_rounded
                    : Icons.stop_circle_outlined,
              ),
              title: Text(line.finished ? '系統を再開' : '系統を終了'),
              onTap: () => Navigator.pop(context, 'finish'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: danger),
              title: const Text('系統を削除', style: TextStyle(color: danger)),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'passage' && selected != null) {
      await _passage(line, selected);
    } else {
      await _menu(action, line);
    }
  }

  Future<void> _menu(String action, CultureLine line) async {
    switch (action) {
      case 'rename':
        final name = await _askText('系統の名前', line.name);
        if (name != null && name.isNotEmpty && mounted) {
          await saveCultureLine(ref, line.copyWith(name: name));
        }
      case 'root':
        final now = ref.read(clockProvider)();
        final newId = ref.read(idGeneratorProvider);
        final first = line.nodes.isEmpty ? null : line.nodes.first;
        final node = CultureNode(
          id: newId(),
          name: '培養${line.roots.length + 1}',
          vessel: first?.vessel ?? CultureVessel.dish,
          startedAt: ceilTo(now, minutes: 5),
          intervalDays: first?.intervalDays ?? 2,
        );
        await saveCultureLine(ref, line.copyWith(nodes: [...line.nodes, node]));
        if (!mounted) return;
        setState(() => _selectedId = node.id);
      case 'finish':
        await saveCultureLine(ref, line.copyWith(finished: !line.finished));
      case 'delete':
        final ok = await _confirm(
          '「${line.name}」を削除しますか？',
          'すべての培養の記録と、カレンダーの継代予定が削除されます。',
        );
        if (!ok || !mounted) return;
        await deleteCultureLine(ref, line);
        if (mounted) Navigator.of(context).pop();
    }
  }

  Future<String?> _askText(String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }
}

/// 上部のカード：選んでいる培養の名前・最終継代・状態。
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.node, required this.line});
  final CultureNode node;
  final CultureLine line;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final lastPassage = [
      for (final n in line.nodes)
        if (n.parentId != null) n.startedAt,
    ]..sort();
    final active = node.isActive;
    return NeoCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      child: Row(
        children: [
          Icon(
            Icons.science_outlined,
            size: 40,
            color: active ? neo.primary : neo.subtle,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node.name,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: neo.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  lastPassage.isEmpty
                      ? '開始：${_date(node.startedAt)}'
                      : '最終継代：${_date(lastPassage.last)}',
                  style: TextStyle(fontSize: 13, color: neo.subtle),
                ),
              ],
            ),
          ),
          _StatusChip(status: node.status),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final CultureNodeStatus status;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final active = status == CultureNodeStatus.active;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: active ? neo.primarySoft : neo.grid,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: active ? neo.primary : neo.subtle,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            status.label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: active ? neo.primary : neo.subtle,
            ),
          ),
        ],
      ),
    );
  }
}

/// 継代の系統図。元株を上に、継代先を下に枝分かれさせて描く。
///
/// 画面の幅に収まらないときは、全体が見えるように縮小する。
/// 「拡大して見る」で全画面にすると、ピンチで拡大・縮小できる。
class CultureTree extends StatelessWidget {
  const CultureTree({
    super.key,
    required this.line,
    required this.selectedId,
    required this.onSelect,
  });

  final CultureLine line;
  final String? selectedId;
  final ValueChanged<CultureNode> onSelect;

  static const maxNodeWidth = 132.0;
  static const minNodeWidth = 80.0;
  static const nodeHeight = 116.0;
  static const hGap = 10.0;

  /// 葉（子のない培養）の数。横に並ぶカードの数になる。
  static int leafCount(CultureLine line) => line.nodes
      .where((n) => !line.nodes.any((k) => k.parentId == n.id))
      .length;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return LayoutBuilder(
      builder: (context, c) {
        // まずカードを少し細くして収める。それでも入らなければ全体を縮小する
        final leaves = leafCount(line);
        final fit = leaves == 0
            ? maxNodeWidth
            : (c.maxWidth - (leaves - 1) * hGap) / leaves;
        final nodeWidth = fit.clamp(minNodeWidth, maxNodeWidth).toDouble();
        final layout = layoutCultureTree(
          line,
          nodeWidth: nodeWidth,
          nodeHeight: nodeHeight,
          hGap: hGap,
        );
        final shrunk = layout.width > c.maxWidth;
        final canvas = _TreeCanvas(
          line: line,
          layout: layout,
          nodeWidth: nodeWidth,
          selectedId: selectedId,
          onSelect: onSelect,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '系統図',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: neo.subtle,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  key: const ValueKey('culture-tree-zoom'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _openZoom(context),
                  icon: const Icon(Icons.zoom_out_map_rounded, size: 18),
                  label: const Text('拡大して見る'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Center(
              child: shrunk
                  ? SizedBox(
                      key: const ValueKey('culture-tree-fitted'),
                      width: c.maxWidth,
                      height: layout.height * c.maxWidth / layout.width,
                      child: FittedBox(fit: BoxFit.contain, child: canvas),
                    )
                  : canvas,
            ),
          ],
        );
      },
    );
  }

  Future<void> _openZoom(BuildContext context) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            _CultureTreeZoomScreen(line: line, selectedId: selectedId),
      ),
    );
    final node = line.node(id);
    if (node != null) onSelect(node);
  }
}

/// カードと線を、決まった配置で描く。
class _TreeCanvas extends StatelessWidget {
  const _TreeCanvas({
    required this.line,
    required this.layout,
    required this.nodeWidth,
    required this.selectedId,
    required this.onSelect,
  });

  final CultureLine line;
  final TreeLayout layout;
  final double nodeWidth;
  final String? selectedId;
  final ValueChanged<CultureNode> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: layout.width,
      height: layout.height,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _EdgePainter(
                layout: layout,
                color: context.neo.line,
                nodeWidth: nodeWidth,
              ),
            ),
          ),
          for (final n in line.nodes)
            if (layout.positions[n.id] != null)
              Positioned(
                left: layout.positions[n.id]!.$1,
                top: layout.positions[n.id]!.$2,
                width: nodeWidth,
                height: CultureTree.nodeHeight,
                child: _NodeCard(
                  key: ValueKey('culture-node-${n.id}'),
                  node: n,
                  selected: n.id == selectedId,
                  onTap: () => onSelect(n),
                ),
              ),
        ],
      ),
    );
  }
}

/// 系統図の全画面表示。ピンチで拡大・縮小、ドラッグで移動。培養をタップすると選んで戻る。
class _CultureTreeZoomScreen extends StatefulWidget {
  const _CultureTreeZoomScreen({required this.line, required this.selectedId});

  final CultureLine line;
  final String? selectedId;

  @override
  State<_CultureTreeZoomScreen> createState() => _CultureTreeZoomScreenState();
}

class _CultureTreeZoomScreenState extends State<_CultureTreeZoomScreen> {
  static const _margin = 16.0;
  final _controller = TransformationController();
  Size? _fittedTo;

  late final TreeLayout _layout = layoutCultureTree(
    widget.line,
    nodeWidth: CultureTree.maxNodeWidth,
    nodeHeight: CultureTree.nodeHeight,
    hGap: CultureTree.hGap,
  );

  /// 画面の大きさで、全体が見える倍率。
  double _fitScale(Size size) {
    final sx = (size.width - _margin * 2) / _layout.width;
    final sy = (size.height - _margin * 2) / _layout.height;
    return [sx, sy, 1.0].reduce((a, b) => a < b ? a : b);
  }

  /// 全体が見えるように、縮小して真ん中に置く。
  void _fit(Size size) {
    final s = _fitScale(size);
    final dx = (size.width - _layout.width * s) / 2;
    final dy = (size.height - _layout.height * s) / 2;
    _controller.value = Matrix4.identity()
      ..setEntry(0, 0, s)
      ..setEntry(1, 1, s)
      ..setEntry(0, 3, dx < _margin ? _margin : dx)
      ..setEntry(1, 3, dy < _margin ? _margin : dy);
    _fittedTo = size;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.line.name),
        actions: [
          IconButton(
            key: const ValueKey('culture-tree-fit'),
            tooltip: '全体を表示',
            icon: const Icon(Icons.fit_screen_rounded),
            onPressed: () {
              final size = _fittedTo;
              if (size != null) _fit(size);
            },
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final size = c.biggest;
          if (_fittedTo != size) _fit(size);
          final fit = _fitScale(size);
          return Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  key: const ValueKey('culture-tree-viewer'),
                  transformationController: _controller,
                  constrained: false,
                  boundaryMargin: EdgeInsets.all(size.longestSide),
                  minScale: fit * 0.8,
                  maxScale: 3,
                  child: _TreeCanvas(
                    line: widget.line,
                    layout: _layout,
                    nodeWidth: CultureTree.maxNodeWidth,
                    selectedId: widget.selectedId,
                    onSelect: (n) => Navigator.of(context).pop(n.id),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 16 + MediaQuery.paddingOf(context).bottom,
                child: IgnorePointer(
                  child: Text(
                    'ピンチで拡大・縮小／培養をタップすると選べます',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: neo.subtle),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter({
    required this.layout,
    required this.color,
    required this.nodeWidth,
  });
  final TreeLayout layout;
  final Color color;
  final double nodeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final w = nodeWidth;
    const h = CultureTree.nodeHeight;
    for (final (parent, child) in layout.edges) {
      final p = layout.positions[parent];
      final c = layout.positions[child];
      if (p == null || c == null) continue;
      final start = Offset(p.$1 + w / 2, p.$2 + h);
      final end = Offset(c.$1 + w / 2, c.$2);
      final midY = (start.dy + end.dy) / 2;
      canvas.drawPath(
        Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(start.dx, midY, end.dx, midY, end.dx, end.dy),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) =>
      old.layout != layout || old.color != color || old.nodeWidth != nodeWidth;
}

/// ツリーの1つの培養。
class _NodeCard extends StatelessWidget {
  const _NodeCard({
    super.key,
    required this.node,
    required this.selected,
    required this.onTap,
  });

  final CultureNode node;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final passaged = node.status == CultureNodeStatus.passaged;
    final footer = switch (node.status) {
      CultureNodeStatus.passaged => '継代しました',
      CultureNodeStatus.active => '次回 ${_date(node.nextPassageAt!)}',
      CultureNodeStatus.stored => '保存中',
      CultureNodeStatus.discarded => '廃棄',
    };
    final faded = node.status == CultureNodeStatus.discarded;

    return Opacity(
      opacity: faded ? 0.55 : 1,
      child: Material(
        color: selected ? neo.primarySoft : neo.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? neo.primary.withValues(alpha: 0.35) : neo.line,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
            child: Column(
              children: [
                SizedBox(
                  height: 26,
                  child: passaged
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: neo.primary,
                          size: 24,
                        )
                      : VesselIcon(
                          vessel: node.vessel,
                          color: node.isActive ? neo.primary : neo.subtle,
                        ),
                ),
                const SizedBox(height: 4),
                Text(
                  node.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: neo.ink,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _date(node.startedAt),
                    style: TextStyle(fontSize: 12, color: neo.subtle),
                  ),
                ),
                const Spacer(),
                Divider(height: 1, color: neo.grid),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    footer,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: passaged || node.isActive
                          ? neo.primary
                          : neo.subtle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 容器のアイコン（シャーレは楕円2つで描く）。
class VesselIcon extends StatelessWidget {
  const VesselIcon({super.key, required this.vessel, required this.color});
  final CultureVessel vessel;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return switch (vessel) {
      CultureVessel.flask => Icon(
        Icons.science_outlined,
        color: color,
        size: 26,
      ),
      CultureVessel.tube => CustomPaint(
        size: const Size(14, 26),
        painter: _TubePainter(color),
      ),
      CultureVessel.dish => CustomPaint(
        size: const Size(34, 22),
        painter: _DishPainter(color),
      ),
    };
  }
}

class _DishPainter extends CustomPainter {
  _DishPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final w = size.width;
    final h = size.height;
    // ふた（上の楕円）と、側面＋底
    canvas.drawOval(Rect.fromLTWH(1, 1, w - 2, h * 0.55), paint);
    final body = Path()
      ..moveTo(1, h * 0.28)
      ..lineTo(1, h * 0.62)
      ..arcTo(
        Rect.fromLTWH(1, h * 0.35, w - 2, h * 0.55),
        3.1416,
        -3.1416,
        false,
      )
      ..lineTo(w - 1, h * 0.28);
    canvas.drawPath(body, paint);
  }

  @override
  bool shouldRepaint(_DishPainter old) => old.color != color;
}

class _TubePainter extends CustomPainter {
  _TubePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final h = size.height;
    // ふち、まっすぐな胴、丸い底。中身の線を1本
    canvas.drawLine(const Offset(0, 1), Offset(w, 1), paint);
    final r = (w - 4) / 2;
    canvas.drawPath(
      Path()
        ..moveTo(2, 1)
        ..lineTo(2, h - 1 - r)
        ..arcToPoint(
          Offset(w - 2, h - 1 - r),
          radius: Radius.circular(r),
          clockwise: false,
        )
        ..lineTo(w - 2, 1),
      paint,
    );
    canvas.drawLine(Offset(2, h * 0.55), Offset(w - 2, h * 0.55), paint);
  }

  @override
  bool shouldRepaint(_TubePainter old) => old.color != color;
}

/// 下部のカード：選んでいる培養の詳細と操作。
class _DetailCard extends StatelessWidget {
  const _DetailCard({
    required this.node,
    required this.onPassage,
    required this.onChange,
    required this.onDelete,
  });

  final CultureNode node;
  final VoidCallback onPassage;
  final ValueChanged<CultureNode> onChange;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    Widget row(
      IconData icon,
      String label,
      Widget value, {
      VoidCallback? onTap,
    }) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 22, color: neo.subtle),
            const SizedBox(width: 14),
            SizedBox(
              width: 110,
              child: Text(label, style: TextStyle(color: neo.ink)),
            ),
            Expanded(child: value),
            if (onTap != null)
              Icon(Icons.chevron_right_rounded, color: neo.subtle),
          ],
        ),
      ),
    );
    TextStyle valueStyle([Color? c]) => TextStyle(
      fontSize: 15,
      color: c ?? neo.ink,
      fontWeight: FontWeight.w500,
    );

    return NeoCard(
      margin: EdgeInsets.zero,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              children: [
                Icon(Icons.calendar_month_outlined, color: neo.ink),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${node.name} の詳細',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: neo.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: neo.grid),
          row(
            Icons.schedule_rounded,
            '開始日',
            Text(_dateTime(node.startedAt), style: valueStyle()),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: node.startedAt,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (d == null || !context.mounted) return;
              final t = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(node.startedAt),
              );
              if (t == null || !context.mounted) return;
              onChange(
                node.copyWith(
                  startedAt: DateTime(d.year, d.month, d.day, t.hour, t.minute),
                ),
              );
            },
          ),
          Divider(height: 1, indent: 52, color: neo.grid),
          row(
            Icons.autorenew_rounded,
            '継代間隔',
            Text('${node.intervalDays} 日', style: valueStyle()),
            onTap: () async {
              final days = await showDialog<int>(
                context: context,
                builder: (context) => SimpleDialog(
                  title: const Text('継代間隔'),
                  children: [
                    for (final d in const [1, 2, 3, 4, 5, 6, 7, 10, 14])
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(context, d),
                        child: Text(d == node.intervalDays ? '✓ $d 日' : '$d 日'),
                      ),
                  ],
                ),
              );
              if (days != null) onChange(node.copyWith(intervalDays: days));
            },
          ),
          Divider(height: 1, indent: 52, color: neo.grid),
          if (node.isActive)
            row(
              Icons.science_outlined,
              '次回継代予定',
              Text(
                _dateTime(node.nextPassageAt!),
                style: valueStyle(neo.primary),
              ),
            )
          else
            row(
              Icons.science_outlined,
              node.status == CultureNodeStatus.passaged ? '継代日' : '状態',
              Text(
                node.status == CultureNodeStatus.passaged &&
                        node.passagedAt != null
                    ? _dateTime(node.passagedAt!)
                    : node.status.label,
                style: valueStyle(),
              ),
            ),
          Divider(height: 1, indent: 52, color: neo.grid),
          row(
            Icons.inventory_2_outlined,
            '容器',
            Text(node.vessel.label, style: valueStyle()),
            onTap: () async {
              final v = await showDialog<CultureVessel>(
                context: context,
                builder: (context) => SimpleDialog(
                  title: const Text('容器'),
                  children: [
                    for (final v in CultureVessel.values)
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(context, v),
                        child: Text(v.label),
                      ),
                  ],
                ),
              );
              if (v != null) onChange(node.copyWith(vessel: v));
            },
          ),
          Divider(height: 1, color: neo.grid),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PopupMenuButton<CultureNodeStatus>(
                  onSelected: (s) => onChange(node.copyWith(status: s)),
                  itemBuilder: (_) => [
                    for (final s in CultureNodeStatus.values)
                      if (s != CultureNodeStatus.passaged)
                        PopupMenuItem(value: s, child: Text(s.label)),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Text(
                      '状態を変更',
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: neo.primary),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onDelete,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFD93025),
                  ),
                  child: const Text('削除'),
                ),
                if (node.isActive)
                  FilledButton.icon(
                    onPressed: onPassage,
                    icon: const Icon(Icons.call_split_rounded, size: 18),
                    label: const Text('継代する'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── 入力シート ─────────────────────────

class _NewLineInput {
  const _NewLineInput(
    this.name,
    this.firstNodeName,
    this.vessel,
    this.start,
    this.intervalDays,
  );
  final String name;
  final String firstNodeName;
  final CultureVessel vessel;
  final DateTime start;
  final int intervalDays;
}

class _NewLineSheet extends StatefulWidget {
  const _NewLineSheet({required this.initial});
  final DateTime initial;

  @override
  State<_NewLineSheet> createState() => _NewLineSheetState();
}

class _NewLineSheetState extends State<_NewLineSheet> {
  final _name = TextEditingController();
  final _first = TextEditingController(text: '元株');
  CultureVessel _vessel = CultureVessel.dish;
  late DateTime _start = widget.initial;
  int _interval = 2;

  @override
  void dispose() {
    _name.dispose();
    _first.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('新しい培養', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '系統の名前（菌種・株名など）',
                hintText: '例：E. coli BL21',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _first,
              decoration: const InputDecoration(labelText: '最初の培養（元株）の名前'),
            ),
            const SectionLabel('容器'),
            PillSelector<CultureVessel>(
              compact: true,
              options: [for (final v in CultureVessel.values) (v, v.label)],
              selected: _vessel,
              onSelected: (v) => setState(() => _vessel = v),
            ),
            const SectionLabel('継代間隔'),
            PillSelector<int>(
              compact: true,
              options: [
                for (final d in const [1, 2, 3, 4, 5, 7]) (d, '$d日'),
              ],
              selected: _interval,
              onSelected: (d) => setState(() => _interval = d),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule_rounded),
              label: Text('開始：${_dateTime(_start)}'),
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _start,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (d == null || !context.mounted) return;
                final t = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(_start),
                );
                if (t == null || !context.mounted) return;
                setState(
                  () => _start = DateTime(
                    d.year,
                    d.month,
                    d.day,
                    t.hour,
                    t.minute,
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            Text(
              '次回継代予定：${_dateTime(DateTime(_start.year, _start.month, _start.day + _interval, _start.hour, _start.minute))}（カレンダーに固定予定として入ります）',
              style: TextStyle(fontSize: 12, color: neo.subtle),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                final name = _name.text.trim();
                final first = _first.text.trim();
                Navigator.pop(
                  context,
                  _NewLineInput(
                    name.isEmpty ? '培養' : name,
                    first.isEmpty ? '元株' : first,
                    _vessel,
                    _start,
                    _interval,
                  ),
                );
              },
              child: const Text('始める'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PassageInput {
  const _PassageInput(this.children, this.at);
  final List<(String, CultureVessel)> children;
  final DateTime at;
}

class _PassageSheet extends StatefulWidget {
  const _PassageSheet({
    required this.line,
    required this.parent,
    required this.initial,
  });
  final CultureLine line;
  final CultureNode parent;
  final DateTime initial;

  @override
  State<_PassageSheet> createState() => _PassageSheetState();
}

class _PassageSheetState extends State<_PassageSheet> {
  int _count = 1;
  late CultureVessel _vessel = widget.parent.vessel;
  late DateTime _at = widget.initial;

  List<String> get _names => [
    for (var i = 0; i < _count; i++) nextPassageName(widget.line, i),
  ];

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${widget.parent.name} を継代',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SectionLabel('何本に分けますか？'),
          PillSelector<int>(
            compact: true,
            options: const [(1, '1本'), (2, '2本'), (3, '3本'), (4, '4本')],
            selected: _count,
            onSelected: (c) => setState(() => _count = c),
          ),
          const SectionLabel('容器'),
          PillSelector<CultureVessel>(
            compact: true,
            options: [for (final v in CultureVessel.values) (v, v.label)],
            selected: _vessel,
            onSelected: (v) => setState(() => _vessel = v),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.schedule_rounded),
            label: Text('継代した日時：${_dateTime(_at)}'),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _at,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (d == null || !context.mounted) return;
              final t = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(_at),
              );
              if (t == null || !context.mounted) return;
              setState(
                () => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute),
              );
            },
          ),
          const SizedBox(height: 8),
          Text(
            'できる培養：${_names.join('、')}\n'
            '継代間隔 ${widget.parent.intervalDays}日を引き継ぎ、次回継代予定をカレンダーに入れます。',
            style: TextStyle(fontSize: 12, color: neo.subtle, height: 1.6),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              _PassageInput([for (final n in _names) (n, _vessel)], _at),
            ),
            child: const Text('継代する'),
          ),
        ],
      ),
    );
  }
}
