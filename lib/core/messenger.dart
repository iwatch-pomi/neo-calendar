import 'package:material_ui/material_ui.dart';

/// 画面（BuildContext）がない場所からメッセージを出すためのキー。
/// `MaterialApp.scaffoldMessengerKey` に渡す。
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

void showGlobalMessage(String message) {
  rootMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
}
