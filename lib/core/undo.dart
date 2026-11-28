import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/change_set.dart';
import '../features/calendar/calendar_actions.dart';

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
  final inverse = await actions.apply(changes);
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
          onPressed: () => actions.apply(inverse),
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
