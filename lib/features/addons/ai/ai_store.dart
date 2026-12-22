import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'ai_models.dart';

/// AI のチャット履歴と保存された AI のおすすめ（users/{uid}/aiMessages・aiBriefs）。
/// 履歴はサーバーが書き、アプリは［元に戻す］などの「操作の記録」だけを書く。
abstract class AiStore {
  /// 古い順に、直近 [limit] 件。
  Future<List<AiMessage>> recentMessages({int limit = 50});

  /// 履歴から1件消す（予定は変わらない。AI も次の依頼からは読まない）。
  /// 戻り値を呼ぶと、同じ場所に戻る。
  Future<Future<void> Function()> deleteMessage(String id);

  /// 「操作の記録」を足す（AI は次の依頼でこれを読む）。
  Future<void> addActivity(String text);

  /// その日・口調の、保存された AI のおすすめ。
  Stream<AiBrief?> watchBrief(String date, AiTone tone);
}

String _briefId(String date, AiTone tone) => '${date}_${tone.name}';

AiBrief? _briefFrom(Map<String, dynamic>? d) {
  if (d == null) return null;
  final at = DateTime.tryParse(d['createdAt'] as String? ?? '');
  return AiBrief(
    items: [
      for (final i in (d['items'] as List?) ?? const [])
        AiSuggestion.fromJson(i),
    ],
    at: at?.toLocal() ?? DateTime.now(),
    costPercent: (d['costPercent'] as num?)?.toDouble() ?? 0,
  );
}

class FirestoreAiStore implements AiStore {
  FirestoreAiStore({required this.uid, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String uid;
  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> get _user =>
      _db.collection('users').doc(uid);

  @override
  Future<List<AiMessage>> recentMessages({int limit = 50}) async {
    final snap = await _user
        .collection('aiMessages')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .get();
    return [
      for (final d in snap.docs.reversed)
        AiMessage(
          id: d.id,
          role: d.data()['role'] as String? ?? 'user',
          content: d.data()['content'] as String? ?? '',
          at: (d.data()['createdAt'] as Timestamp?)?.toDate(),
        ),
    ];
  }

  /// 書き込みを少しだけ待つ。通信できないときは端末に溜まり、あとで送られる（待ち続けない）。
  static Future<void> _settle(Future<Object?> write) => write
      .then<void>((_) {})
      .timeout(const Duration(seconds: 3), onTimeout: () {});

  @override
  Future<Future<void> Function()> deleteMessage(String id) async {
    final doc = _user.collection('aiMessages').doc(id);
    final data = (await doc.get()).data();
    if (data == null) return () async {};
    await _settle(doc.delete());
    return () => _settle(doc.set(data));
  }

  @override
  Future<void> addActivity(String text) => _settle(
    _user.collection('aiMessages').add({
      'role': 'user',
      'content': text,
      'createdAt': FieldValue.serverTimestamp(),
    }),
  );

  @override
  Stream<AiBrief?> watchBrief(String date, AiTone tone) => _user
      .collection('aiBriefs')
      .doc(_briefId(date, tone))
      .snapshots()
      .map((s) => _briefFrom(s.data()));
}

/// デモモード・テスト用。
class MemoryAiStore implements AiStore {
  final messages = <AiMessage>[];
  final _briefs = <String, AiBrief>{};
  final _changes = StreamController<void>.broadcast();

  @override
  Future<List<AiMessage>> recentMessages({int limit = 50}) async =>
      messages.length <= limit
      ? [...messages]
      : messages.sublist(messages.length - limit);

  int _nextId = 0;

  void _add(String role, String content) => messages.add(
    AiMessage(
      id: 'm${_nextId++}',
      role: role,
      content: content,
      at: DateTime.now(),
    ),
  );

  @override
  Future<Future<void> Function()> deleteMessage(String id) async {
    final i = messages.indexWhere((m) => m.id == id);
    if (i < 0) return () async {};
    final m = messages.removeAt(i);
    return () async => messages.insert(i.clamp(0, messages.length), m);
  }

  @override
  Future<void> addActivity(String text) async => _add('user', text);

  void addExchange(String user, String assistant) {
    _add('user', user);
    _add('assistant', assistant);
  }

  void saveBrief(String date, AiTone tone, AiBrief brief) {
    _briefs[_briefId(date, tone)] = brief;
    _changes.add(null);
  }

  @override
  Stream<AiBrief?> watchBrief(String date, AiTone tone) async* {
    yield _briefs[_briefId(date, tone)];
    await for (final _ in _changes.stream) {
      yield _briefs[_briefId(date, tone)];
    }
  }
}
