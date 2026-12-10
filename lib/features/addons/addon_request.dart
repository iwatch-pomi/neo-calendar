import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// 「ほしいアドオン」の要望。開発者が Firebase コンソールの addonRequests で読む。
@immutable
class AddonRequest {
  const AddonRequest({
    required this.title,
    this.detail = '',
    this.scenes = const [],
  });

  /// どんなアドオンがほしいか（一言）。
  final String title;

  /// 詳しく（どんな場面で、何ができると嬉しいか）。
  final String detail;

  /// 使う場面（[addonRequestScenes] から選ぶ）。
  final List<String> scenes;

  static const maxTitleLength = 60;
  static const maxDetailLength = 1000;

  AddonRequest normalized() => AddonRequest(
    title: title.trim(),
    detail: detail.trim(),
    scenes: [
      for (final s in addonRequestScenes)
        if (scenes.contains(s)) s,
    ],
  );

  /// 送れる内容か。送れないときは理由を返す。
  String? get problem {
    final t = title.trim();
    if (t.isEmpty) return 'ほしいアドオンを一言で書いてください';
    if (t.length > maxTitleLength) return '一言は$maxTitleLength文字までです';
    if (detail.trim().length > maxDetailLength) {
      return '詳しい内容は$maxDetailLength文字までです';
    }
    return null;
  }
}

/// 使う場面の選択肢。
const addonRequestScenes = ['研究・実験', '学習', '仕事', '日常', 'その他'];

/// 要望の送り先。
abstract class AddonRequestService {
  Future<void> submit(AddonRequest request);
}

/// 本番：Firestore の addonRequests に書く（本人は書くだけで、読めない。firestore.rules）。
/// アカウントを削除すると、Cloud Functions がその人の要望も消す。
class FirestoreAddonRequestService implements AddonRequestService {
  FirestoreAddonRequestService({required this.uid, FirebaseFirestore? db})
    : _db = db ?? FirebaseFirestore.instance;

  final String uid;
  final FirebaseFirestore _db;

  @override
  Future<void> submit(AddonRequest request) async {
    final r = request.normalized();
    if (r.problem case final p?) throw ArgumentError(p);
    final write = _db.collection('addonRequests').add({
      'uid': uid,
      'title': r.title,
      'detail': r.detail,
      'scenes': r.scenes,
      'platform': defaultTargetPlatform.name,
      'createdAt': FieldValue.serverTimestamp(),
    });
    try {
      await write.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      // 電波がないときは端末に残り、通信が戻ると Firestore が送る
    }
  }
}

/// デモモード・テスト：送った要望を覚えておくだけ。
class MemoryAddonRequestService implements AddonRequestService {
  final List<AddonRequest> sent = [];

  @override
  Future<void> submit(AddonRequest request) async {
    final r = request.normalized();
    if (r.problem case final p?) throw ArgumentError(p);
    sent.add(r);
  }
}

final demoAddonRequestServiceProvider = Provider<MemoryAddonRequestService>(
  (ref) => MemoryAddonRequestService(),
);

final addonRequestServiceProvider = Provider<AddonRequestService>((ref) {
  if (ref.watch(demoModeProvider)) {
    return ref.watch(demoAddonRequestServiceProvider);
  }
  final user = ref.watch(currentUserProvider).value;
  if (user == null) throw StateError('サインイン前に要望を送ろうとしました');
  return FirestoreAddonRequestService(uid: user.uid);
});
