import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';

/// 右上のアカウントメニュー（サインアウトなど）。
class AccountMenuButton extends ConsumerWidget {
  const AccountMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demo = ref.watch(demoModeProvider);
    final user = ref.watch(currentUserProvider).value;
    return PopupMenuButton<String>(
      tooltip: 'アカウント',
      icon: const Icon(Icons.account_circle_outlined),
      onSelected: (v) {
        if (v == 'signout') ref.read(authServiceProvider).signOut();
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          enabled: false,
          child: Text(
            demo
                ? 'デモモード（端末内のみ・同期なし）'
                : (user?.email ?? user?.displayName ?? 'サインイン中'),
          ),
        ),
        if (!demo) const PopupMenuItem(value: 'signout', child: Text('サインアウト')),
      ],
    );
  }
}
