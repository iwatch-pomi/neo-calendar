import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/event_tint.dart';
import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../core/widgets.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import '../../calendar/widgets/block_tile.dart';
import '../addon.dart';
import '../addon_registry.dart';
import '../../notifications/notification_settings.dart';
import '../../notifications/notify_picker.dart';
import 'routine_logic.dart';

/// ルーティン：曜日ごとにくり返す予定（時間割・毎週のゼミ・ジムなど）を登録するアドオン。
/// カレンダーでの色（色・濃さ）もルーティンごとに選べる。
class RoutineAddon extends CalendarAddon {
  const RoutineAddon();

  @override
  String get id => routineAddonId;
  @override
  String get name => 'ルーティン（時間割）';

  @override
  String get tabLabel => 'ルーティン';
  @override
  String get whereToUse => '「開く」で時間割を登録すると、毎週の予定がカレンダーに入ります';
  @override
  String get tagline => '曜日ごとにくり返す予定を、色分けして登録';
  @override
  String get description =>
      '「月・水 1限 線形代数」「毎週木曜 ゼミ」のように、曜日と時間を決めてくり返す予定を登録できます。'
      '時間割のように一覧で見られ、カレンダーでの色（色と濃さ）もルーティンごとに選べます。'
      '学期などの期間も決められます。1回だけの休みは、その日の予定を消すだけでOKです。';
  @override
  IconData get icon => Icons.event_repeat_rounded;
  @override
  Color get color => NeoColors.light.primary;
  @override
  List<AddonPreview> get previews => const [
    AddonPreview(
      'assets/addon_previews/routine_1.webp',
      '時間割のように、曜日ごとのルーティンを一覧で見られます',
    ),
    AddonPreview(
      'assets/addon_previews/routine_2.webp',
      '色と濃さを選べます。カレンダーでもその色で表示',
    ),
  ];

  @override
  Widget buildHome(BuildContext context) => const RoutineHomeScreen();

  @override
  List<QuickAction> quickActions() => [
    QuickAction(
      label: 'ルーティンを追加',
      icon: icon,
      run: (context, ref, at) => openRoutineEditor(context, at: at),
    ),
  ];
}

/// 保存してあるルーティン。
final routinesProvider = Provider<List<Routine>>((ref) {
  final config =
      ref.watch(addonConfigProvider).value?[routineAddonId] ?? const {};
  return routinesFromConfig(config);
});

final routineControllerProvider = Provider<RoutineController>(
  (ref) => RoutineController(ref),
);

/// ルーティンの保存と、カレンダーの予定づくり。
///
/// 予定はリポジトリに直接書く（Googleカレンダーへの追加や「元に戻す」の対象にしない）。
class RoutineController {
  RoutineController(this.ref);

  final Ref ref;
  Future<void>? _extending;

  DateTime _now() => ref.read(clockProvider)();
  List<Routine> get routines => ref.read(routinesProvider);

  Future<void> _saveAll(List<Routine> list) => ref
      .read(repositoryProvider)
      .setAddonConfig(routineAddonId, routinesToConfig(list));

  /// ルーティンを保存し、これからの予定を作り直す。
  Future<void> save(Routine routine) async {
    final repo = ref.read(repositoryProvider);
    final existing = await repo.getGroup(routine.groupId);
    final (changes, saved) = rebuildRoutine(routine, existing, _now());
    if (!changes.isEmpty) await repo.apply(changes);
    await _saveAll([
      for (final r in routines)
        if (r.id != routine.id) r,
      saved,
    ]);
  }

  /// これから（今以降）の、このルーティンの予定の数（完了したものは除く）。
  Future<int> upcomingCount(Routine routine) async {
    final existing = await ref
        .read(repositoryProvider)
        .getGroup(routine.groupId);
    return removeRoutineBlocks(existing, _now()).deleteBlockIds.length;
  }

  /// ルーティンを消す。[removeUpcoming] なら、これからの予定も消す（終わった予定は残す）。
  Future<void> delete(Routine routine, {bool removeUpcoming = true}) async {
    final repo = ref.read(repositoryProvider);
    if (removeUpcoming) {
      final existing = await repo.getGroup(routine.groupId);
      final changes = removeRoutineBlocks(existing, _now());
      if (!changes.isEmpty) await repo.apply(changes);
    }
    await _saveAll([
      for (final r in routines)
        if (r.id != routine.id) r,
    ]);
  }

  /// 日がたって足りなくなった予定を足す（アプリを開いたとき・戻ったとき）。
  Future<void> extendAll() =>
      _extending ??= _extend().whenComplete(() => _extending = null);

  Future<void> _extend() async {
    if (!ref.read(addonIsEnabledProvider(routineAddonId))) return;
    final list = routines;
    if (list.isEmpty) return;
    final repo = ref.read(repositoryProvider);
    final now = _now();
    final today = dateOnly(now);
    final existing = await repo.getBlocks(
      today,
      addDays(today, routineHorizonDays + 1),
    );
    final (changes, updated) = extendRoutines(list, existing, now);
    if (!changes.isEmpty) await repo.apply(changes);
    final moved = [
      for (final (i, r) in updated.indexed)
        if (r.generatedUntil != list[i].generatedUntil) r,
    ];
    if (moved.isNotEmpty) await _saveAll(updated);
  }
}

/// アプリを開いたとき・アプリに戻ったときに、ルーティンの予定を足す。
class RoutineAutoExtend extends ConsumerStatefulWidget {
  const RoutineAutoExtend({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<RoutineAutoExtend> createState() => _RoutineAutoExtendState();
}

/// アドオンがオンのときのルーティン（オフなら null）。
final _activeRoutinesProvider = Provider<List<Routine>?>((ref) {
  if (!ref.watch(addonIsEnabledProvider(routineAddonId))) return null;
  return ref.watch(routinesProvider);
});

class _RoutineAutoExtendState extends ConsumerState<RoutineAutoExtend>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(_activeRoutinesProvider, (_, routines) {
      if (routines != null && routines.isNotEmpty) _extend();
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _extend();
  }

  void _extend() {
    if (!mounted) return;
    unawaited(
      ref.read(routineControllerProvider).extendAll().catchError((Object e) {
        debugPrint('ルーティンの予定を足せませんでした: $e');
      }),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// ルーティンの追加・編集の画面を開く。[at] は新しく作るときの曜日と時刻の初期値。
Future<void> openRoutineEditor(
  BuildContext context, {
  Routine? routine,
  DateTime? at,
}) => Navigator.of(context).push(routineEditorRoute(routine: routine, at: at));

Route<void> routineEditorRoute({Routine? routine, DateTime? at}) =>
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => RoutineEditorScreen(routine: routine, at: at),
    );

class RoutineHomeScreen extends ConsumerWidget {
  const RoutineHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final routines = ref.watch(routinesProvider);
    final today = dateOnly(ref.watch(clockProvider)());

    return Scaffold(
      appBar: AppBar(title: const Text('ルーティン（時間割）')),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('routine-add'),
        heroTag: null,
        onPressed: () => openRoutineEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('ルーティンを追加'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          if (routines.isEmpty)
            NeoCard(
              margin: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '曜日ごとにくり返す予定を登録しましょう',
                    style: TextStyle(
                      color: neo.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '例：「月・水 9:00–10:30 線形代数」「木 16:30–18:00 ゼミ」「火・金 19:00 ジム」\n'
                    '登録すると、カレンダーに毎週の予定が入ります。色と濃さも選べます。',
                    style: TextStyle(
                      color: neo.subtle,
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            const SectionLabel('時間割'),
            RoutineTimetable(
              routines: [
                for (final r in routines)
                  if (r.endDate == null || !r.endDate!.isBefore(today)) r,
              ],
              onTap: (r) => openRoutineEditor(context, routine: r),
            ),
            const SectionLabel('ルーティンの一覧'),
            NeoCard(
              margin: EdgeInsets.zero,
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, r) in routines.indexed) ...[
                    if (i > 0) Divider(height: 1, indent: 56, color: neo.grid),
                    _RoutineTile(
                      routine: r,
                      ended: r.endDate != null && r.endDate!.isBefore(today),
                      onTap: () => openRoutineEditor(context, routine: r),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '今日から${routineHorizonDays ~/ 7}週間先までの予定をカレンダーに入れ、アプリを開くたびに先の分を足します。'
              '1回だけ休むときは、カレンダーでその日の予定を消してください。',
              style: TextStyle(color: neo.subtle, fontSize: 12, height: 1.6),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoutineTile extends StatelessWidget {
  const _RoutineTile({
    required this.routine,
    required this.ended,
    required this.onTap,
  });

  final Routine routine;
  final bool ended;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final r = routine;
    final sample = r.blockOn(r.startDate);
    final period = [
      if (r.endDate != null) '${_md(r.startDate)}〜${_md(r.endDate!)}',
      if (ended) '終了',
    ].join(' · ');
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: neo.eventFill(sample),
          shape: BoxShape.circle,
          border: Border.all(color: neo.eventAccent(sample), width: 2),
        ),
      ),
      title: Text(
        r.title,
        style: TextStyle(color: ended ? neo.subtle : neo.ink),
      ),
      subtitle: Text(
        [
          '${weekdaysLabel(r.weekdays)} ${minutesRange(r.startMin, r.endMin)}',
          r.kind == BlockKind.fixed ? 'ずらせない' : 'ずらせる',
          if (period.isNotEmpty) period,
        ].join(' · '),
      ),
      trailing: Icon(Icons.chevron_right_rounded, color: neo.subtle),
    );
  }
}

/// 曜日を列にした時間割。
class RoutineTimetable extends StatelessWidget {
  const RoutineTimetable({
    super.key,
    required this.routines,
    required this.onTap,
  });

  final List<Routine> routines;
  final void Function(Routine) onTap;

  static const _hourHeight = 46.0;
  static const _timeWidth = 34.0;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    // 平日はいつも出し、土日はルーティンがあるときだけ出す
    final days = [
      for (var w = 1; w <= 7; w++)
        if (w <= 5 || routines.any((r) => r.weekdays.contains(w))) w,
    ];
    var startHour = 9;
    var endHour = 18;
    if (routines.isNotEmpty) {
      startHour = routines.map((r) => r.startMin ~/ 60).reduce(_min);
      endHour = routines.map((r) => (r.endMin + 59) ~/ 60).reduce(_max);
      if (endHour - startHour < 6) endHour = (startHour + 6).clamp(0, 24);
    }
    final height = (endHour - startHour) * _hourHeight;
    double y(int minutes) => (minutes / 60 - startHour) * _hourHeight;

    return NeoCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: _timeWidth),
              for (final w in days)
                Expanded(
                  child: Center(
                    child: Text(
                      weekdayLabels[w - 1],
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: w >= 6 ? neo.subtle : neo.ink,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: _timeWidth,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var h = startHour; h < endHour; h++)
                        Positioned(
                          top: (h - startHour) * _hourHeight - 6,
                          left: 0,
                          right: 6,
                          child: Text(
                            '$h:00',
                            textAlign: TextAlign.right,
                            style: TextStyle(fontSize: 10, color: neo.subtle),
                          ),
                        ),
                    ],
                  ),
                ),
                for (final w in days)
                  Expanded(
                    child: Stack(
                      children: [
                        for (var h = startHour; h < endHour; h++)
                          Positioned(
                            top: (h - startHour) * _hourHeight,
                            left: 0,
                            right: 0,
                            child: Container(height: 1, color: neo.grid),
                          ),
                        for (final r in routines)
                          if (r.weekdays.contains(w))
                            Positioned(
                              top: y(r.startMin),
                              height: (y(r.endMin) - y(r.startMin)).clamp(
                                14,
                                double.infinity,
                              ),
                              left: 1.5,
                              right: 1.5,
                              child: _TimetableCell(
                                routine: r,
                                onTap: () => onTap(r),
                              ),
                            ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _md(DateTime d) => '${d.month}/${d.day}';

int _min(int a, int b) => a < b ? a : b;
int _max(int a, int b) => a > b ? a : b;

class _TimetableCell extends StatelessWidget {
  const _TimetableCell({required this.routine, required this.onTap});

  final Routine routine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final sample = routine.blockOn(routine.startDate);
    return Opacity(
      opacity: neo.eventOpacity(sample),
      child: Material(
        color: neo.eventFill(sample),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(neo.r(6)),
          side: BorderSide(color: neo.eventBorder(sample)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(3, 2, 2, 2),
            child: Text(
              routine.title,
              maxLines: 3,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontSize: 10,
                height: 1.15,
                fontWeight: FontWeight.w600,
                color: neo.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ルーティンの追加・編集。
class RoutineEditorScreen extends ConsumerStatefulWidget {
  const RoutineEditorScreen({super.key, this.routine, this.at});

  final Routine? routine;
  final DateTime? at;

  @override
  ConsumerState<RoutineEditorScreen> createState() =>
      _RoutineEditorScreenState();
}

class _RoutineEditorScreenState extends ConsumerState<RoutineEditorScreen> {
  late final TextEditingController _title;
  late final TextEditingController _note;
  late Set<int> _weekdays;
  late int _startMin;
  late int _endMin;
  late BlockKind _kind;
  late EventTint _tint;
  late TintStrength _strength;
  late DateTime _startDate;
  DateTime? _endDate;
  List<int>? _notify;
  bool _busy = false;

  bool get _isNew => widget.routine == null;

  @override
  void initState() {
    super.initState();
    final r = widget.routine;
    final today = dateOnly(ref.read(clockProvider)());
    final at = widget.at;
    _title = TextEditingController(text: r?.title ?? '');
    _note = TextEditingController(text: r?.note ?? '');
    _weekdays = {...?r?.weekdays};
    if (r == null && at != null) _weekdays.add(at.weekday);
    final atMin = at == null ? 9 * 60 : (at.hour * 60 + at.minute) ~/ 15 * 15;
    _startMin = r?.startMin ?? atMin.clamp(0, 23 * 60);
    _endMin = r?.endMin ?? (_startMin + 90).clamp(_startMin + 15, 24 * 60);
    _kind = r?.kind ?? BlockKind.fixed;
    _tint = r?.tint ?? EventTint.blue;
    _strength = r?.strength ?? TintStrength.normal;
    _startDate = r?.startDate ?? today;
    _endDate = r?.endDate;
    _notify = r?.notifyOffsets;
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Routine _current() {
    final base =
        widget.routine ??
        Routine(
          id: ref.read(idGeneratorProvider)(),
          title: '',
          weekdays: const {},
          startMin: 0,
          endMin: 0,
          startDate: _startDate,
        );
    return base.copyWith(
      title: _title.text.trim(),
      weekdays: _weekdays,
      startMin: _startMin,
      endMin: _endMin,
      kind: _kind,
      tint: _tint,
      strength: _strength,
      startDate: _startDate,
      endDate: _endDate,
      clearEndDate: _endDate == null,
      note: _note.text.trim(),
      notifyOffsets: _notify,
      clearNotifyOffsets: _notify == null,
    );
  }

  String? get _problem {
    if (_title.text.trim().isEmpty) return 'タイトルを入れてください';
    if (_weekdays.isEmpty) return '曜日を1つ以上選んでください';
    if (_endMin <= _startMin) return '終わりの時刻を、始まりより後にしてください';
    if (_endDate != null && _endDate!.isBefore(_startDate)) {
      return '期間の終わりを、始まりより後にしてください';
    }
    return null;
  }

  Future<void> _save() async {
    final problem = _problem;
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(routineControllerProvider).save(_current());
      if (!mounted) return;
      showMessage(
        context,
        _isNew ? 'ルーティンを追加しました' : 'ルーティンを保存しました（これからの予定も変えました）',
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMessage(context, '保存できませんでした：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final routine = widget.routine!;
    final controller = ref.read(routineControllerProvider);
    final count = await controller.upcomingCount(routine);
    if (!mounted) return;
    final removeUpcoming = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('「${routine.title}」を削除しますか？'),
        content: Text(
          count == 0
              ? 'ルーティンを削除します。カレンダーの終わった予定はそのまま残ります。'
              : 'これからの予定（$count件）もカレンダーから消します。終わった予定・完了した予定は残ります。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル'),
          ),
          if (count > 0)
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('予定は残す'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除する'),
          ),
        ],
      ),
    );
    if (removeUpcoming == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await controller.delete(routine, removeUpcoming: removeUpcoming);
      if (!mounted) return;
      showMessage(context, 'ルーティンを削除しました');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMessage(context, '削除できませんでした：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickTime({required bool start}) async {
    final m = start ? _startMin : _endMin;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: (m ~/ 60) % 24, minute: m % 60),
    );
    if (t == null || !mounted) return;
    setState(() {
      final picked = t.hour * 60 + t.minute;
      if (start) {
        final len = _endMin - _startMin;
        _startMin = picked;
        _endMin = (picked + len).clamp(picked + 5, 24 * 60);
      } else {
        // 0:00 は「その日の終わり」として扱う
        _endMin = picked == 0 ? 24 * 60 : picked;
      }
    });
  }

  Future<void> _pickDate({required bool start}) async {
    final d = await showDatePicker(
      context: context,
      initialDate: start ? _startDate : (_endDate ?? _startDate),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    setState(() => start ? _startDate = d : _endDate = d);
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final preview = _current().blockOn(_startDate);
    final label = TextStyle(fontSize: 12, color: neo.subtle);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'ルーティンを追加' : 'ルーティンを編集'),
        actions: [
          TextButton(
            key: const ValueKey('routine-save'),
            onPressed: _busy ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
        children: [
          TextField(
            key: const ValueKey('routine-title'),
            controller: _title,
            autofocus: _isNew,
            decoration: const InputDecoration(labelText: 'タイトル（例：線形代数）'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(child: Text('くり返す曜日', style: label)),
              TextButton(
                onPressed: () => setState(() => _weekdays = {1, 2, 3, 4, 5}),
                child: const Text('平日'),
              ),
              TextButton(
                onPressed: () =>
                    setState(() => _weekdays = {1, 2, 3, 4, 5, 6, 7}),
                child: const Text('毎日'),
              ),
            ],
          ),
          Row(
            children: [
              for (var w = 1; w <= 7; w++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: _WeekdayButton(
                      key: ValueKey('routine-weekday-$w'),
                      label: weekdayLabels[w - 1],
                      selected: _weekdays.contains(w),
                      onTap: () => setState(
                        () => _weekdays.contains(w)
                            ? _weekdays.remove(w)
                            : _weekdays.add(w),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text('時間', style: label),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickTime(start: true),
                  child: Text(minutesRange(_startMin, _endMin).split('–')[0]),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('–'),
              ),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickTime(start: false),
                  child: Text(minutesRange(_startMin, _endMin).split('–')[1]),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text('種類', style: label),
          const SizedBox(height: 6),
          SegmentedButton<BlockKind>(
            segments: const [
              ButtonSegment(
                value: BlockKind.fixed,
                icon: Icon(Icons.lock_rounded),
                label: Text('ずらせない'),
              ),
              ButtonSegment(
                value: BlockKind.flex,
                icon: Icon(Icons.swap_vert_rounded),
                label: Text('ずらせる'),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (v) => setState(() => _kind = v.single),
          ),
          const SizedBox(height: 24),
          Text('カレンダーでの色', style: label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 10,
            children: [
              for (final t in EventTint.values)
                _TintSwatch(
                  key: ValueKey('routine-tint-${t.name}'),
                  tint: t,
                  selected: _tint == t,
                  onTap: () => setState(() => _tint = t),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('濃さ', style: label),
          const SizedBox(height: 6),
          SegmentedButton<TintStrength>(
            segments: [
              for (final s in TintStrength.values)
                ButtonSegment(value: s, label: Text(s.label)),
            ],
            selected: {_strength},
            onSelectionChanged: (v) => setState(() => _strength = v.single),
          ),
          const SizedBox(height: 12),
          Text('カレンダーでの見え方', style: label),
          const SizedBox(height: 6),
          BlockTile(
            key: const ValueKey('routine-preview'),
            block: preview.copyWith(
              title: preview.title.isEmpty ? 'タイトル' : preview.title,
            ),
            height: 58,
            addonIcon: Icons.event_repeat_rounded,
          ),
          const SizedBox(height: 24),
          Text('期間', style: label),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickDate(start: true),
                  child: Text('${formatDay(_startDate)}から'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickDate(start: false),
                  child: Text(
                    _endDate == null ? '終わりなし' : '${formatDay(_endDate!)}まで',
                  ),
                ),
              ),
            ],
          ),
          if (_endDate != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() => _endDate = null),
                child: const Text('終わりをなしにする'),
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'メモ（教室など）'),
            maxLines: 2,
          ),
          const SizedBox(height: 8),
          EventNotifyTile(
            value: _notify,
            category: NotifyCategory.routine,
            onChanged: (v) => setState(() => _notify = v),
          ),
          const SizedBox(height: 8),
          Text(
            _isNew
                ? '保存すると、今日から${routineHorizonDays ~/ 7}週間先までの予定がカレンダーに入ります。'
                : '保存すると、これからの予定はこの内容に作り直されます（その日だけ変えた予定も元に戻ります）。'
                      '終わった予定・完了した予定はそのままです。',
            style: TextStyle(color: neo.subtle, fontSize: 12, height: 1.6),
          ),
          if (!_isNew) ...[
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: _busy ? null : _delete,
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('このルーティンを削除'),
              style: TextButton.styleFrom(foregroundColor: neo.fixed),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeekdayButton extends StatelessWidget {
  const _WeekdayButton({
    super.key,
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
      shape: CircleBorder(
        side: BorderSide(color: selected ? neo.primary : neo.line),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: AspectRatio(
          aspectRatio: 1,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : neo.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TintSwatch extends StatelessWidget {
  const _TintSwatch({
    super.key,
    required this.tint,
    required this.selected,
    required this.onTap,
  });

  final EventTint tint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final color = tint.color;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 68,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color ?? neo.flexFill,
                gradient: color == null
                    ? LinearGradient(
                        colors: [
                          neo.card,
                          neo.card,
                          neo.flexFill,
                          neo.flexFill,
                        ],
                        stops: const [0, 0.5, 0.5, 1],
                      )
                    : null,
                border: Border.all(
                  color: selected ? neo.ink : neo.line,
                  width: selected ? 2.5 : 1,
                ),
              ),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: color == null ? neo.ink : Colors.white,
                    )
                  : null,
            ),
            const SizedBox(height: 4),
            Text(
              tint.label,
              style: TextStyle(
                fontSize: 11,
                color: selected ? neo.ink : neo.subtle,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
