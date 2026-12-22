import 'picked_file.dart';

export 'picked_file.dart';

/// この端末でファイルを選べるか。
const canPickTextFile = false;

Future<PickedTextFile?> pickTextFile({
  required List<String> accept,
  required int maxBytes,
}) async => throw UnsupportedError('ファイルを選べるのは Web 版だけです');
