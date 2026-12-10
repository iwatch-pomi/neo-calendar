import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/env.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';

/// アドオンストア（Webサイト）で配っている予定パックを読み込む。
///
/// 予定パックは「データだけ」のアドオン（予定の名前と時間の並び）なので、
/// アプリを更新しなくてもストアから追加できる。プログラムは読み込まない。

/// ストアのパックを読めなかった・中身がおかしい。
class StorePackException implements Exception {
  const StorePackException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// パックの ID（英小文字・数字・- _。リンクにそのまま入るので短く制限する）。
final _packId = RegExp(r'^[a-z0-9][a-z0-9_-]{0,39}$');

bool isValidStoreId(String id) => _packId.hasMatch(id);

/// 制限（ストアの JSON が壊れていたり、大きすぎたりしても取り込まない）。
const maxStorePackItems = 30;
const maxStorePackNameLength = 40;
const maxStorePackTitleLength = 60;

/// ストアの JSON（`{name, items: [{title, offsetMin, durationMin, kind}]}`）を予定パックにする。
/// [newId] は端末で使う新しい ID。
PlanPack parseStorePack(Object? json, {required String newId}) {
  const broken = StorePackException('予定パックの中身を読めませんでした');
  if (json is! Map) throw broken;
  final name = json['name'];
  final items = json['items'];
  if (name is! String || items is! List) throw broken;
  final trimmed = name.trim();
  if (trimmed.isEmpty || trimmed.length > maxStorePackNameLength) throw broken;
  if (items.isEmpty || items.length > maxStorePackItems) throw broken;

  final parsed = <TemplateItem>[];
  for (final raw in items) {
    if (raw is! Map) throw broken;
    final title = raw['title'];
    final offset = raw['offsetMin'];
    final duration = raw['durationMin'];
    final kind = raw['kind'] ?? 'flex';
    if (title is! String || offset is! int || duration is! int) throw broken;
    final t = title.trim();
    if (t.isEmpty || t.length > maxStorePackTitleLength) throw broken;
    if (offset < 0 || offset > 24 * 60) throw broken;
    if (duration < 5 || duration > 12 * 60) throw broken;
    if (kind != 'fixed' && kind != 'flex') throw broken;
    parsed.add(
      TemplateItem(
        title: t,
        offsetMin: offset,
        durationMin: duration,
        kind: kind == 'fixed' ? BlockKind.fixed : BlockKind.flex,
      ),
    );
  }
  parsed.sort((a, b) => a.offsetMin.compareTo(b.offsetMin));
  return PlanPack(id: newId, name: trimmed, items: parsed);
}

/// パックの JSON の読み込み先。
/// [folder] は `packs`（予定パック）か `themes`（着せかえ）。
abstract class StorePackSource {
  Future<Object?> fetch(String packId, {String folder = 'packs'});
}

const _storeFolders = {'packs', 'themes'};

/// 本番：ストアの `/packs/<id>.json`。ストアの URL 以外からは読まない。
class HttpStorePackSource implements StorePackSource {
  HttpStorePackSource({required this.baseUrl, http.Client? client})
    : _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;

  static const _maxBytes = 64 * 1024;

  @override
  Future<Object?> fetch(String packId, {String folder = 'packs'}) async {
    if (!isValidStoreId(packId) || !_storeFolders.contains(folder)) {
      throw const StorePackException('見つかりませんでした');
    }
    final http.Response res;
    try {
      res = await _client
          .get(Uri.parse('$baseUrl/$folder/$packId.json'))
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      throw const StorePackException('ストアにつながりませんでした。通信できる場所でお試しください');
    }
    if (res.statusCode == 404) {
      throw const StorePackException('見つかりませんでした');
    }
    if (res.statusCode != 200 || res.bodyBytes.length > _maxBytes) {
      throw const StorePackException('読み込めませんでした');
    }
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw const StorePackException('中身を読めませんでした');
    }
  }
}

/// デモモード・ストアの URL が無いとき：アプリに入っている見本（store/public/packs/・themes/ と同じもの）。
class AssetStorePackSource implements StorePackSource {
  const AssetStorePackSource();

  @override
  Future<Object?> fetch(String packId, {String folder = 'packs'}) async {
    if (!isValidStoreId(packId) || !_storeFolders.contains(folder)) {
      throw const StorePackException('見つかりませんでした');
    }
    try {
      return jsonDecode(
        await rootBundle.loadString('store/public/$folder/$packId.json'),
      );
    } catch (_) {
      throw const StorePackException('見つかりませんでした');
    }
  }
}

/// アドオンストアの URL（末尾の / なし）。空ならストアへの入口を出さない。
final addonStoreUrlProvider = Provider<String>((ref) => Env.addonStoreUrl);

final storePackSourceProvider = Provider<StorePackSource>((ref) {
  final base = ref.watch(addonStoreUrlProvider);
  if (ref.watch(demoModeProvider) || base.isEmpty) {
    return const AssetStorePackSource();
  }
  return HttpStorePackSource(baseUrl: base);
});

/// ストアのパック（端末用の新しい ID を付けたもの）。
final storePackProvider = FutureProvider.autoDispose.family<PlanPack, String>((
  ref,
  packId,
) async {
  final json = await ref.read(storePackSourceProvider).fetch(packId);
  return parseStorePack(json, newId: ref.read(idGeneratorProvider)());
});
