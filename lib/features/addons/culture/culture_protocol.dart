import '../../../data/models.dart';

/// 培養プロトコル：培養開始からの経過時間ごとの作業。
///
/// 培養の作業は「菌の都合」で時刻が決まるため、生成される予定はすべて
/// ずらせない予定（fixed）になる。
class CultureProtocol {
  const CultureProtocol({
    required this.id,
    required this.name,
    required this.description,
    required this.steps,
  });

  final String id;
  final String name;
  final String description;
  final List<TemplateItem> steps;

  Duration get span {
    final last = steps
        .map((s) => s.offsetMin + s.durationMin)
        .fold(0, (a, b) => a > b ? a : b);
    return Duration(minutes: last);
  }
}

TemplateItem _step(String title, {required double hours, int minutes = 15}) =>
    TemplateItem(
      title: title,
      offsetMin: (hours * 60).round(),
      durationMin: minutes,
      kind: BlockKind.fixed,
    );

/// 組み込みのプロトコル。
final builtinProtocols = <CultureProtocol>[
  CultureProtocol(
    id: 'ecoli_overnight',
    name: '大腸菌：前培養 → 本培養',
    description: '一晩前培養し、翌朝に植え継いでOD600を追う',
    steps: [
      _step('前培養 植菌', hours: 0, minutes: 20),
      _step('本培養へ植え継ぎ', hours: 16, minutes: 20),
      _step('OD600 測定', hours: 18, minutes: 10),
      _step('OD600 測定', hours: 19, minutes: 10),
      _step('OD600 測定・誘導', hours: 20, minutes: 15),
      _step('集菌', hours: 24, minutes: 40),
    ],
  ),
  CultureProtocol(
    id: 'subculture_3d',
    name: '継代培養（3日ごと×4回）',
    description: '72時間ごとに継代、毎日観察',
    steps: [
      _step('継代 #1', hours: 0, minutes: 30),
      _step('観察', hours: 24, minutes: 10),
      _step('観察', hours: 48, minutes: 10),
      _step('継代 #2', hours: 72, minutes: 30),
      _step('観察', hours: 96, minutes: 10),
      _step('観察', hours: 120, minutes: 10),
      _step('継代 #3', hours: 144, minutes: 30),
      _step('観察', hours: 168, minutes: 10),
      _step('観察', hours: 192, minutes: 10),
      _step('継代 #4', hours: 216, minutes: 30),
    ],
  ),
  CultureProtocol(
    id: 'yeast_batch',
    name: '酵母：バッチ培養',
    description: '植菌から48時間で回収',
    steps: [
      _step('植菌', hours: 0, minutes: 15),
      _step('観察・OD測定', hours: 12, minutes: 10),
      _step('観察・OD測定', hours: 24, minutes: 10),
      _step('観察・OD測定', hours: 36, minutes: 10),
      _step('回収', hours: 48, minutes: 30),
    ],
  ),
  CultureProtocol(
    id: 'plate_colony',
    name: 'プレート：コロニー観察',
    description: '塗布後16・24・48時間で観察',
    steps: [
      _step('プレート塗布', hours: 0, minutes: 20),
      _step('コロニー観察', hours: 16, minutes: 10),
      _step('コロニー観察・カウント', hours: 24, minutes: 15),
      _step('最終観察・撮影', hours: 48, minutes: 15),
    ],
  ),
];

CultureProtocol? protocolById(String id) =>
    builtinProtocols.where((p) => p.id == id).firstOrNull;
