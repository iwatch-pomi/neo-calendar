import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/time_utils.dart';
import '../features/auth/auth_service.dart';
import 'firestore_repository.dart';
import 'memory_repository.dart';
import 'models.dart';
import 'repository.dart';

/// Firebase を使わず端末メモリだけで動かすデモモードか。`main` で上書きする。
final demoModeProvider = Provider<bool>((ref) => true);

/// 現在時刻。テストやスクリーンショット用に差し替えられる。
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

const _uuid = Uuid();
final idGeneratorProvider = Provider<String Function()>((ref) => _uuid.v4);

final authServiceProvider = Provider<AuthService>((ref) {
  return ref.watch(demoModeProvider)
      ? DemoAuthService()
      : FirebaseAuthService();
});

final currentUserProvider = StreamProvider<AppUser?>(
  (ref) => ref.watch(authServiceProvider).authStateChanges(),
);

/// デモモード用のメモリリポジトリ（`main` でサンプルデータ入りに上書きする）。
final memoryRepositoryProvider = Provider<MemoryRepository>(
  (ref) => MemoryRepository(),
);

final repositoryProvider = Provider<CalendarRepository>((ref) {
  if (ref.watch(demoModeProvider)) return ref.watch(memoryRepositoryProvider);
  final user = ref.watch(currentUserProvider).value;
  if (user == null) {
    throw StateError('サインイン前にリポジトリへアクセスしました');
  }
  return FirestoreRepository(uid: user.uid);
});

/// 1分ごとに更新される現在時刻（現在時刻の線などに使う）。
final nowTickerProvider = StreamProvider<DateTime>((ref) async* {
  final clock = ref.watch(clockProvider);
  yield clock();
  yield* Stream.periodic(const Duration(seconds: 30), (_) => clock());
});

/// タイムラインで表示中の日。
class SelectedDay extends Notifier<DateTime> {
  @override
  DateTime build() => dateOnly(ref.read(clockProvider)());

  void set(DateTime day) => state = dateOnly(day);
  void shift(int days) => state = addDays(state, days);
  void today() => state = dateOnly(ref.read(clockProvider)());

  /// 月を移動する（日は移動先の月末を超えないよう丸める）。
  void shiftMonth(int months) {
    final lastDay = DateTime(state.year, state.month + months + 1, 0).day;
    state = DateTime(
      state.year,
      state.month + months,
      state.day > lastDay ? lastDay : state.day,
    );
  }
}

final selectedDayProvider = NotifierProvider<SelectedDay, DateTime>(
  SelectedDay.new,
);

final dayBlocksProvider = StreamProvider.family<List<Block>, DateTime>((
  ref,
  day,
) {
  final d = dateOnly(day);
  return ref.watch(repositoryProvider).watchBlocks(d, addDays(d, 1));
});

final rangeBlocksProvider =
    StreamProvider.family<List<Block>, (DateTime, DateTime)>((ref, range) {
      return ref.watch(repositoryProvider).watchBlocks(range.$1, range.$2);
    });

final groupBlocksProvider = StreamProvider.family<List<Block>, String>(
  (ref, groupId) => ref.watch(repositoryProvider).watchGroup(groupId),
);

final todosProvider = StreamProvider<List<Todo>>(
  (ref) => ref.watch(repositoryProvider).watchTodos(),
);

/// 受信箱（まだ予定に入れていないToDo）。期限→優先度の順。
final inboxProvider = Provider<List<Todo>>((ref) {
  final todos = ref.watch(todosProvider).value ?? const [];
  final inbox = todos.where((t) => t.isUnscheduled).toList()
    ..sort((a, b) {
      if (a.due != null && b.due != null) {
        final c = a.due!.compareTo(b.due!);
        if (c != 0) return c;
      } else if (a.due != null) {
        return -1;
      } else if (b.due != null) {
        return 1;
      }
      final p = b.priority.compareTo(a.priority);
      if (p != 0) return p;
      return (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0));
    });
  return inbox;
});

/// ToDoから配置された予定を todoId で引けるようにしたもの（前後の期間のみ）。
final todoBlocksProvider = Provider<Map<String, Block>>((ref) {
  final today = dateOnly(ref.watch(clockProvider)());
  final blocks =
      ref
          .watch(rangeBlocksProvider((addDays(today, -7), addDays(today, 60))))
          .value ??
      const <Block>[];
  return {
    for (final b in blocks)
      if (b.todoId != null) b.todoId!: b,
  };
});

final addonEnabledProvider = StreamProvider<Map<String, bool>>(
  (ref) => ref.watch(repositoryProvider).watchAddonEnabled(),
);

final addonConfigProvider = StreamProvider<Map<String, Map<String, Object?>>>(
  (ref) => ref.watch(repositoryProvider).watchAddonConfigs(),
);

final planPacksProvider = StreamProvider<List<PlanPack>>(
  (ref) => ref.watch(repositoryProvider).watchPlanPacks(),
);

final culturesProvider = StreamProvider<List<CultureLine>>(
  (ref) => ref.watch(repositoryProvider).watchCultures(),
);
