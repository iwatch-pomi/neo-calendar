import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/change_set.dart';
import '../features/calendar/calendar_actions.dart';
import 'messenger.dart';

/// 保存を断られたときなどの文言。
const saveFailedMessage = '保存できませんでした。もう一度お試しください';

/// 差分を反映し、「元に戻す」付きのスナックバーを出す。
Future<void> applyWithUndo(
  BuildContext context,
  WidgetRef ref,
  ChangeSet changes,
  String message,
) async {
  if (changes.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final actions = ref.read(calendarActionsProvider);
  final ChangeSet inverse;
  try {
    inverse = await actions.apply(changes);
  } catch (e) {
    debugPrint('保存できませんでした: $e');
    showGlobalMessage(saveFailedMessage);
    return;
  }
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        // アクション付きでも自動で消す（既定では消えない）
        persist: false,
        action: SnackBarAction(
          label: '元に戻す',
          onPressed: () async {
            try {
              await actions.apply(inverse);
            } catch (e) {
              debugPrint('元に戻せませんでした: $e');
              showGlobalMessage(saveFailedMessage);
            }
          },
        ),
      ),
    );
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
}
