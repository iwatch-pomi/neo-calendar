import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/google_sign_in_init.dart';
import '../../../core/messenger.dart';
import '../../../core/theme.dart';
import 'google_calendar_controller.dart';
import 'google_calendar_remote.dart';

/// アプリの起動時と、アプリに戻ってきたときに Googleカレンダーを同期する。
/// 有料プラン（ミニ以上）に入っていないときは同期しない。
///
/// Web 版では、Google の確認が切れていたら、画面の上に「Googleと同期する」を出す
/// （Web ではブラウザの決まりで、ボタンを押したときにしか確認を取り直せないため）。
class GoogleCalendarAutoSync extends ConsumerStatefulWidget {
  const GoogleCalendarAutoSync({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<GoogleCalendarAutoSync> createState() =>
      _GoogleCalendarAutoSyncState();
}

class _GoogleCalendarAutoSyncState extends ConsumerState<GoogleCalendarAutoSync>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 設定とプランが読み込まれて「使える」と分かった時点で同期する
    ref.listenManual(googleCalendarActiveProvider, (_, active) {
      if (!active) return;
      // Web：ボタンを押したときにすぐ Google の画面を出せるよう、先に準備しておく
      if (ref.read(googleCalendarAuthorizerProvider).needsUserGesture) {
        ensureGoogleSignInInitialized().catchError((_) {});
      }
      _sync();
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  void _sync() {
    if (!mounted) return;
    ref.read(googleCalendarControllerProvider).autoSync();
  }

  @override
  Widget build(BuildContext context) {
    final show =
        ref.watch(googleWebAuthNeededProvider) &&
        ref.watch(googleCalendarActiveProvider);
    if (!show) return widget.child;
    return Column(
      children: [
        const _ReauthBanner(),
        Expanded(child: widget.child),
      ],
    );
  }
}

/// Web 版：Google の確認を取り直して同期するための帯。
class _ReauthBanner extends ConsumerStatefulWidget {
  const _ReauthBanner();

  @override
  ConsumerState<_ReauthBanner> createState() => _ReauthBannerState();
}

class _ReauthBannerState extends ConsumerState<_ReauthBanner> {
  bool _busy = false;

  Future<void> _reauth() async {
    setState(() => _busy = true);
    try {
      final n = await ref
          .read(googleCalendarControllerProvider)
          .reauthorizeAndSync();
      showGlobalMessage(n == 0 ? 'Googleカレンダーと同期しました' : '$n件の予定を更新しました');
    } on GoogleCalendarException catch (e) {
      showGlobalMessage('Googleカレンダーのエラー：${e.message}');
    } catch (e) {
      showGlobalMessage('Googleの確認ができませんでした。もう一度お試しください');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Material(
      key: const ValueKey('gcal-web-reauth'),
      color: neo.primarySoft,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Row(
            children: [
              Icon(Icons.sync_problem_rounded, size: 20, color: neo.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Googleカレンダーと同期するには、Googleの確認が必要です',
                  style: TextStyle(fontSize: 12.5, color: neo.ink, height: 1.4),
                ),
              ),
              TextButton(
                onPressed: _busy ? null : _reauth,
                child: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Googleと同期する'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
