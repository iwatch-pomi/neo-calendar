/// 選んだファイル（中身は文字列）。
class PickedTextFile {
  const PickedTextFile({required this.name, required this.text});
  final String name;
  final String text;
}

/// 選んだファイルが大きすぎる。
class PickedFileTooLarge implements Exception {
  const PickedFileTooLarge();
}
