import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'picked_file.dart';

export 'picked_file.dart';

/// この端末でファイルを選べるか。
const canPickTextFile = true;

/// ファイルを選ぶ画面を出し、選んだファイルを文字列で読む。選ばずに閉じたら null。
/// [maxBytes] より大きいときは [PickedFileTooLarge]。
Future<PickedTextFile?> pickTextFile({
  required List<String> accept,
  required int maxBytes,
}) {
  final done = Completer<PickedTextFile?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept.join(',');

  Future<void> read() async {
    final file = input.files?.item(0);
    if (file == null) {
      done.complete(null);
      return;
    }
    if (file.size > maxBytes) {
      done.completeError(const PickedFileTooLarge());
      return;
    }
    try {
      final text = (await file.text().toDart).toDart;
      done.complete(PickedTextFile(name: file.name, text: text));
    } catch (e) {
      done.completeError(e);
    }
  }

  input.addEventListener(
    'change',
    ((web.Event _) {
      unawaited(read());
    }).toJS,
  );
  // 選ばずに閉じたとき（対応しているブラウザだけ。対応していなければ待ったままになるが、画面は動く）
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      if (!done.isCompleted) done.complete(null);
    }).toJS,
  );
  input.click();
  return done.future;
}
