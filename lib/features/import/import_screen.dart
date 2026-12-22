import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/file_pick/file_pick.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/change_set.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../addons/culture/culture_logic.dart';
import '../addons/plan_pack/plan_pack_addon.dart';
import 'legacy_import.dart';

/// ファイルを選ぶ処理。選べない端末（スマホのアプリ）では null。テストでは差し替える。
final importFilePickerProvider = Provider<Future<PickedTextFile?> Function()?>(
  (ref) => canPickTextFile
      ? () => pickTextFile(
          accept: const ['.json', '.ics', 'application/json', 'text/calendar'],
          maxBytes: maxImportBytes,
        )
      : null,
);

/// 1回に書き込む件数（Firestore の1回の書き込みは500件まで）。
const _chunk = 400;

/// 取り込む。[onProgress] には 0〜1 の進み具合を渡す。
Future<void> runImport(
  CalendarRepository repo,
  ImportBundle b, {
  void Function(double progress)? onProgress,
}) async {
  final steps = <Future<void> Function()>[
    for (var i = 0; i < b.blocks.length; i += _chunk)
      () => repo.apply(
        ChangeSet(upsertBlocks: b.blocks.skip(i).take(_chunk).toList()),
      ),
    for (var i = 0; i < b.todos.length; i += _chunk)
      () => repo.apply(
        ChangeSet(upsertTodos: b.todos.skip(i).take(_chunk).toList()),
      ),
    for (final p in b.packs) () => repo.savePlanPack(p),
    for (final line in b.cultures)
      () async {
        await repo.saveCulture(line);
        // 培養中のものは、次回の継代をカレンダーに入れる（培養管理で保存したときと同じ）
        final changes = syncPassageBlocks(
          line,
          await repo.getGroup(line.groupId),
        );
        if (!changes.isEmpty) await repo.apply(changes);
      },
    if (b.packs.isNotEmpty)
      () => repo.setAddonEnabled(PlanPackAddon.addonId, true),
    if (b.cultures.isNotEmpty) () => repo.setAddonEnabled(cultureAddonId, true),
  ];
  for (var i = 0; i < steps.length; i++) {
    await steps[i]();
    onProgress?.call((i + 1) / steps.length);
  }
  // 旧ラボカレのデータはいずれ消えるので、サーバーに届いてから「引き継ぎました」と出す
  await repo.flush().timeout(const Duration(seconds: 60));
}

/// 旧ラボカレから書き出したデータを取り込む画面。
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

enum _Step { choose, confirm, importing, done }

class _ImportScreenState extends ConsumerState<ImportScreen> {
  _Step _step = _Step.choose;
  ImportBundle? _bundle;
  String? _fileName;
  String? _error;
  double _progress = 0;

  Future<void> _pick() async {
    final pick = ref.read(importFilePickerProvider);
    if (pick == null) return;
    setState(() => _error = null);
    try {
      final file = await pick();
      if (file == null || !mounted) return;
      final bundle = parseImportFile(
        file.name,
        file.text,
        now: ref.read(clockProvider)(),
      );
      if (bundle.isEmpty) {
        setState(() => _error = 'このファイルには、取り込めるデータがありませんでした');
        return;
      }
      setState(() {
        _bundle = bundle;
        _fileName = file.name;
        _step = _Step.confirm;
      });
    } on ImportFormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on PickedFileTooLarge {
      if (!mounted) return;
      setState(() => _error = 'ファイルが大きすぎます（10MB まで）');
    } catch (_) {
      if (mounted) setState(() => _error = 'ファイルを読めませんでした');
    }
  }

  Future<void> _import() async {
    final bundle = _bundle!;
    setState(() {
      _step = _Step.importing;
      _progress = 0;
    });
    try {
      await runImport(
        ref.read(repositoryProvider),
        bundle,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) setState(() => _step = _Step.done);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _step = _Step.confirm;
        _error =
            '途中で取り込めなくなりました。通信できるところで、もう一度「取り込む」を押してください'
            '（取り込み済みのものは増えずに上書きされます）';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final canPick = ref.watch(importFilePickerProvider) != null;
    return Scaffold(
      appBar: AppBar(title: const Text('旧ラボカレから引き継ぐ')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: switch (_step) {
                _Step.choose => [
                  Text(
                    '旧ラボカレ（labcale.com）で書き出したファイルから、予定などを取り込みます。',
                    style: TextStyle(color: neo.ink, height: 1.6),
                  ),
                  const SizedBox(height: 16),
                  const _HowTo(),
                  const SizedBox(height: 16),
                  const _WhatMoves(),
                  const SizedBox(height: 20),
                  if (canPick)
                    FilledButton.icon(
                      key: const ValueKey('import-pick'),
                      onPressed: _pick,
                      icon: const Icon(Icons.upload_file_rounded),
                      label: const Text('ファイルを選ぶ（.json / .ics）'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                    )
                  else
                    _Note(
                      key: const ValueKey('import-web-only'),
                      icon: Icons.computer_rounded,
                      text:
                          'ファイルの取り込みは、Web 版（パソコンのブラウザ）でできます。'
                          '同じアカウントでサインインして取り込むと、このアプリにも同じ予定が出ます。',
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    _ErrorText(_error!),
                  ],
                ],
                _Step.confirm || _Step.importing => [
                  Text(
                    _bundle!.source.label,
                    style: TextStyle(color: neo.subtle, fontSize: 12),
                  ),
                  Text(
                    _fileName ?? '',
                    style: TextStyle(
                      color: neo.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Counts(bundle: _bundle!),
                  const SizedBox(height: 12),
                  Text(
                    '同じファイルをもう一度取り込んでも、予定は増えません'
                    '（取り込んだ予定は、書き出したときの内容で上書きされます）。',
                    style: TextStyle(color: neo.subtle, fontSize: 12.5),
                  ),
                  if (_bundle!.source != ImportSource.legacyJson) ...[
                    const SizedBox(height: 8),
                    Text(
                      '.ics は予定だけです。ToDo・テンプレート・培地の記録も引き継ぐときは、'
                      '「すべて（.json）」で書き出したファイルを取り込んでください。',
                      style: TextStyle(color: neo.subtle, fontSize: 12.5),
                    ),
                  ],
                  const SizedBox(height: 20),
                  if (_step == _Step.importing) ...[
                    LinearProgressIndicator(value: _progress),
                    const SizedBox(height: 8),
                    Text(
                      '取り込んでいます… 画面を閉じずにお待ちください',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: neo.subtle, fontSize: 12.5),
                    ),
                  ] else ...[
                    FilledButton(
                      key: const ValueKey('import-run'),
                      onPressed: _import,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: const Text('取り込む'),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _step = _Step.choose;
                        _bundle = null;
                        _error = null;
                      }),
                      child: const Text('別のファイルを選ぶ'),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    _ErrorText(_error!),
                  ],
                ],
                _Step.done => [
                  const SizedBox(height: 24),
                  Icon(
                    Icons.check_circle_rounded,
                    size: 56,
                    color: neo.primary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '引き継ぎました！',
                    key: const ValueKey('import-done'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: neo.ink,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '今日から、新しいラボカレでそのまま使えます。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: neo.subtle),
                  ),
                  const SizedBox(height: 16),
                  _Counts(bundle: _bundle!),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: const Text('閉じる'),
                  ),
                ],
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _HowTo extends StatelessWidget {
  const _HowTo();

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    const steps = [
      '旧ラボカレにサインインし、「マイページ」を開く',
      '「データの書き出し」の「すべて（.json）」を押して保存する',
      'このページの「ファイルを選ぶ」で、保存したファイルを選ぶ',
    ];
    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('引き継ぎ方', padding: EdgeInsets.only(bottom: 8)),
          for (final (i, s) in steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${i + 1}. ',
                    style: TextStyle(
                      color: neo.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      s,
                      style: TextStyle(color: neo.ink, height: 1.5),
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

class _WhatMoves extends StatelessWidget {
  const _WhatMoves();

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    TextStyle style() => TextStyle(color: neo.ink, fontSize: 13, height: 1.6);
    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('引き継げるもの', padding: EdgeInsets.only(bottom: 4)),
          Text(
            '・予定（実験操作は「ずらせる予定」、待機・培養は「ずらせない予定」になります）\n'
            '・ToDo\n'
            '・テンプレート → アドオン「複数予定の一括登録」の予定パック\n'
            '・継代培養の記録 → アドオン「微生物実験の培養管理」',
            style: style(),
          ),
          const SizedBox(height: 10),
          const SectionLabel('引き継げないもの', padding: EdgeInsets.only(bottom: 4)),
          Text(
            '・装置と予約、予定どうしのつながり（依存関係）\n'
            '・研究室・共有・コメント',
            style: style().copyWith(color: neo.subtle),
          ),
        ],
      ),
    );
  }
}

class _Counts extends StatelessWidget {
  const _Counts({required this.bundle});
  final ImportBundle bundle;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final rows = [
      ('予定', bundle.blocks.length),
      ('ToDo', bundle.todos.length),
      ('予定パック（テンプレート）', bundle.packs.length),
      ('培養の系統', bundle.cultures.length),
    ];
    return NeoCard(
      child: Column(
        children: [
          for (final (label, n) in rows)
            if (n > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(label, style: TextStyle(color: neo.ink)),
                    ),
                    Text(
                      '$n件',
                      style: TextStyle(
                        color: neo.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          if (bundle.skipped > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '日時が読めない・終日の予定 ${bundle.skipped}件は取り込みません',
                style: TextStyle(color: neo.subtle, fontSize: 12),
              ),
            ),
          if (bundle.recurring > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'くり返しの予定 ${bundle.recurring}件は、最初の1回だけを取り込みます',
                key: const ValueKey('import-recurring'),
                style: TextStyle(color: neo.subtle, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return NeoCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: neo.subtle),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(color: neo.ink, height: 1.6)),
          ),
        ],
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    key: const ValueKey('import-error'),
    style: TextStyle(color: context.neo.fixed, height: 1.5),
  );
}
