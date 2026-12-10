import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'google_calendar_controller.dart';

/// アプリの起動時と、アプリに戻ってきたときに Googleカレンダーを同期する。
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
    // 設定が読み込まれて「接続済み」と分かった時点で同期する
    ref.listenManual(googleCalendarConfigProvider.select((c) => c.connected), (
      _,
      connected,
    ) {
      if (connected) _sync();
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
  Widget build(BuildContext context) => widget.child;
}
