import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_install.dart';
import '../../core/app_platform.dart';
import '../../core/env.dart';
import '../../core/open_url.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../addons/ai/ai_models.dart';
import '../addons/ai/ai_paywall.dart';
import '../addons/ai/ai_providers.dart';
import '../addons/ai/billing_service.dart';
import '../auth/auth_service.dart';
import '../home_tabs.dart';
import '../import/import_screen.dart';
import '../notifications/notification_settings.dart';
import '../notifications/notification_settings_screen.dart';
import 'tab_settings_screen.dart';

/// 設定：アカウント・通知・表示（週の開始曜日など）。
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final demo = ref.watch(demoModeProvider);
    final user = ref.watch(currentUserProvider).value;
    final hiddenTabs = ref.watch(homeTabsProvider).hidden;
    final inboxCount = ref.watch(inboxProvider).length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
          children: [
            const PageHeader(title: '設定'),
            // タブに出していない画面は、ここから開く
            if (hiddenTabs.isNotEmpty) ...[
              const SectionLabel(
                'タブにない画面',
                padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
              ),
              _Group(
                children: [
                  for (final t in hiddenTabs)
                    _Row(
                      key: ValueKey('settings-open-${t.id}'),
                      icon: t.icon,
                      title: t.label,
                      subtitle: t.id == HomeTab.tasks && inboxCount > 0
                          ? '未配置 $inboxCount件'
                          : null,
                      onTap: () => switch (t.addon) {
                        null => ref.read(homeTabProvider.notifier).set(t.id),
                        final addon => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: addon.buildHome),
                        ),
                      },
                    ),
                ],
              ),
            ],
            const SectionLabel(
              'アカウント',
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            _Group(
              children: [
                _Row(
                  icon: Icons.person_outline_rounded,
                  title: demo
                      ? 'デモモード'
                      : (user?.displayName ?? user?.email ?? 'サインイン中'),
                  subtitle: demo
                      ? '端末内のみに保存（同期なし）'
                      : (user?.email ?? 'クラウドに同期中'),
                ),
                if (!demo)
                  _Row(
                    icon: Icons.logout_rounded,
                    title: 'サインアウト',
                    onTap: () => ref.read(authServiceProvider).signOut(),
                  ),
                if (!demo)
                  _Row(
                    icon: Icons.person_remove_outlined,
                    title: 'アカウントを削除',
                    destructive: true,
                    onTap: () => _deleteAccount(context, ref),
                  ),
              ],
            ),
            const SectionLabel(
              '有料プラン',
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            _Group(
              children: [
                _Row(
                  key: const ValueKey('settings-plan'),
                  icon: Icons.workspace_premium_outlined,
                  title: '有料プラン',
                  // 加入中のプランは、開いた画面に「加入中」と出る
                  // （ここでは問い合わせない。設定を開くたびにサーバーに聞かないため）
                  subtitle: 'Googleカレンダー連携・AIアシスタント',
                  onTap: () => openPaywall(context),
                ),
              ],
            ),
            const SectionLabel(
              '通知',
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            _Group(
              children: [
                _Row(
                  key: const ValueKey('settings-notifications'),
                  icon: Icons.notifications_none_rounded,
                  title: '予定の通知',
                  subtitle: notificationSummary(
                    ref.watch(notificationSettingsProvider),
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const NotificationSettingsScreen(),
                    ),
                  ),
                ),
              ],
            ),
            const SectionLabel(
              '表示',
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            _Group(
              children: [
                _Row(
                  icon: Icons.view_agenda_outlined,
                  title: 'ホームの表示',
                  trailing: PillSelector<HomeView>(
                    compact: true,
                    options: const [
                      (HomeView.list, 'リスト'),
                      (HomeView.timeline, 'タイムライン'),
                    ],
                    selected: settings.homeView,
                    onSelected: notifier.setHomeView,
                  ),
                ),
                _Row(
                  icon: Icons.date_range_outlined,
                  title: '週の開始曜日',
                  trailing: PillSelector<bool>(
                    compact: true,
                    options: const [(true, '月曜日'), (false, '日曜日')],
                    selected: settings.weekStartsOnMonday,
                    onSelected: notifier.setWeekStartsOnMonday,
                  ),
                ),
                _Row(
                  key: const ValueKey('settings-tabs'),
                  icon: Icons.swap_horiz_rounded,
                  title: 'タブの並び替え',
                  subtitle: 'タブの順番と、出すものを選べます',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const TabSettingsScreen(),
                    ),
                  ),
                ),
              ],
            ),
            if (ref.watch(appInstallProvider).available) ...[
              const SectionLabel(
                'アプリとして使う',
                padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
              ),
              _Group(
                children: [
                  _Row(
                    key: const ValueKey('settings-install'),
                    icon: Icons.add_to_home_screen_rounded,
                    title: 'ホーム画面に追加',
                    subtitle: 'アイコンから開けて、画面を広く使えます',
                    onTap: () =>
                        installWebApp(context, ref.read(appInstallProvider)),
                  ),
                ],
              ),
            ],
            const SectionLabel(
              'データ',
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            _Group(
              children: [
                _Row(
                  key: const ValueKey('settings-import'),
                  icon: Icons.move_to_inbox_outlined,
                  title: '旧ラボカレから引き継ぐ',
                  subtitle: '書き出したファイル（.json / .ics）から取り込みます',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ImportScreen(),
                    ),
                  ),
                ),
              ],
            ),
            const SectionLabel(
              'アプリについて',
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            _Group(
              children: [
                _Row(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'ラボカレ',
                  subtitle: '予定が崩れても、計画を立て直せる。',
                ),
              ],
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'ずらせない予定は白い枠、ずらせる予定は薄いグリーンで表示します。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: neo.subtle),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  key: const ValueKey('settings-terms'),
                  onPressed: () => openUrl(context, Env.termsUrl),
                  child: const Text('利用規約'),
                ),
                TextButton(
                  key: const ValueKey('settings-privacy'),
                  onPressed: () => openUrl(context, Env.privacyPolicyUrl),
                  child: const Text('プライバシーポリシー'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

const _danger = Color(0xFFD93025);

/// アカウントを消すと、有料プランの支払いがどうなるか。
/// Web（Stripe）の契約はサーバーが終わらせるが、ストアの定期購入は本人しか解約できない。
@visibleForTesting
String deletePaymentNote(AiStatus? status) {
  final stores = {...?status?.subscriptions.map((s) => s.store)};
  final store = AppPlatform.current == AppPlatform.android
      ? 'Google Play'
      : 'App Store';
  final onStore =
      '$store で加入した有料プランは、アカウントを削除しても支払いが止まりません。'
      '$store のサブスクリプションから解約してください。';
  const onWeb = 'Web で加入した有料プランは、削除するとすぐに終わり、次の請求はありません（残りの期間の返金はありません）。';
  return [
    if (stores.contains(PlanStore.web)) onWeb,
    if (stores.isEmpty || stores.any((s) => s != PlanStore.web)) onStore,
  ].join('\n\n');
}

/// アカウントとクラウドのデータを削除する（App Storeの審査要件）。
Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
  final auth = ref.read(authServiceProvider);
  final repo = ref.read(repositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  final prefs = ref.read(sharedPreferencesProvider);
  final uid = ref.read(currentUserProvider).value?.uid;

  // 有料プランをどこで契約しているか（分からなければ、両方の場合の説明を出す）
  AiStatus? status;
  try {
    status = await ref
        .read(aiStatusNotifierProvider)
        .load()
        .timeout(const Duration(seconds: 5));
  } catch (_) {}
  if (!context.mounted) return;

  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('アカウントを削除しますか？'),
      content: Text(
        'すべての予定・タスク・アドオンの設定がクラウドから削除され、元に戻せません。'
        '削除の前に、もう一度サインインの確認を行います。\n\n'
        '${deletePaymentNote(status)}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: TextButton.styleFrom(foregroundColor: _danger),
          child: const Text('削除する'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;

  String? password;
  if (auth.usesPassword) {
    password = await showDialog<String>(
      context: context,
      builder: (context) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('パスワードの確認'),
          content: TextField(
            controller: controller,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'パスワード'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, controller.text),
              style: TextButton.styleFrom(foregroundColor: _danger),
              child: const Text('削除する'),
            ),
          ],
        );
      },
    );
    if (password == null || !context.mounted) return;
  }

  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );
  try {
    await auth.deleteAccount(
      deleteData: repo.deleteAllUserData,
      password: password,
    );
    if (uid != null) await PurchaseOwner.forget(prefs, uid);
    navigator.pop();
    messenger.showSnackBar(const SnackBar(content: Text('アカウントを削除しました')));
  } catch (e) {
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(content: Text('削除できませんでした：${authErrorMessage(e)}')),
    );
  }
}

/// 行をまとめ、間を薄い線で区切る。
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    // iOSの設定画面のように、カードの枠は付けず上下の細い線だけで区切る
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.symmetric(horizontal: BorderSide(color: neo.line)),
      ),
      child: Column(
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) Divider(height: 1, indent: 50, color: neo.grid),
            c,
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.destructive = false,
  });

  /// 取り消せない操作（iOSの設定と同じく赤い文字で示す）。
  final bool destructive;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: destructive ? _danger : neo.subtle),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: destructive ? _danger : neo.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(fontSize: 12, color: neo.subtle),
                    ),
                  ],
                ],
              ),
            ),
            ?trailing,
            if (onTap != null && trailing == null && !destructive)
              Icon(Icons.chevron_right_rounded, color: neo.subtle),
          ],
        ),
      ),
    );
  }
}
