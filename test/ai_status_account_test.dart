import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_service.dart';
import 'package:neo_calendar/features/auth/auth_service.dart';

/// サーバーの代わり：アカウントごとのプランを返す。
class _PerUserAiService implements AiService {
  _PerUserAiService(this.uid, this.plans);
  final String? Function() uid;
  final Map<String, AiPlan> plans;
  int statusCalls = 0;

  AiStatus get _status {
    final plan = plans[uid()] ?? AiPlan.none;
    return AiStatus(
      plan: plan,
      usage: AiUsage(remainingPercent: plan.hasAi ? 100 : 0),
      briefsLeft: 0,
      modes: const [],
    );
  }

  @override
  Future<AiStatus> status() async {
    statusCalls++;
    return _status;
  }

  @override
  Future<AiStatus> refreshPlan() async => _status;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('アカウントが変わったら、前のアカウントのプランを使わずに聞き直す', () async {
    final users = StreamController<AppUser?>.broadcast();
    String? uid;
    final service = _PerUserAiService(() => uid, {'old': AiPlan.plus});
    final container = ProviderContainer(
      overrides: [
        demoModeProvider.overrideWithValue(false),
        currentUserProvider.overrideWith((ref) => users.stream),
        aiServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(() {
      container.dispose();
      users.close();
    });
    container.listen(aiStatusProvider, (_, _) {});

    Future<AiPlan> planAfter(String? next) async {
      uid = next;
      users.add(next == null ? null : AppUser(uid: next));
      await pumpEventQueue();
      return (await container.read(aiStatusNotifierProvider).load()).plan;
    }

    // 有料プランのアカウント
    expect(await planAfter('old'), AiPlan.plus);
    // アカウントを削除して、別のアカウントを作った
    expect(await planAfter(null), AiPlan.none);
    expect(await planAfter('new'), AiPlan.none);
    // 同じアカウントのままなら、聞き直さない
    final calls = service.statusCalls;
    users.add(const AppUser(uid: 'new', email: 'x@example.com'));
    await pumpEventQueue();
    await container.read(aiStatusNotifierProvider).load();
    expect(service.statusCalls, calls);
  });
}
