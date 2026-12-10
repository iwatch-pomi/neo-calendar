import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../addons/addon_registry.dart';
import '../calendar/widgets/event_card.dart';
import '../home_shell.dart';
import '../todo/todo_editor.dart';

Future<void> openSearch(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SearchScreen()));

/// 予定とタスクをタイトルで探す。予定は前後3か月が対象。
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _matches(String title, String q) =>
      title.toLowerCase().contains(q.toLowerCase());

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final now = ref.watch(clockProvider)();
    final today = dateOnly(now);
    final range = (addDays(today, -90), addDays(today, 91));
    final blocks = ref.watch(rangeBlocksProvider(range)).value ?? const [];
    final todos = ref.watch(todosProvider).value ?? const <Todo>[];
    final q = _query.text.trim();

    final hitBlocks = q.isEmpty
        ? const <Block>[]
        : (blocks.where((b) => _matches(b.title, q)).toList()
            ..sort((a, b) => a.start.compareTo(b.start)));
    final hitTodos = q.isEmpty
        ? const <Todo>[]
        : todos.where((t) => _matches(t.title, q)).toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: TextField(
            controller: _query,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: '予定やタスクを検索',
              prefixIcon: Icon(Icons.search_rounded, color: neo.subtle),
              filled: true,
              fillColor: neo.grid,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
      ),
      body: q.isEmpty
          ? Center(
              child: Text(
                '前後3か月の予定と、すべてのタスクから探します',
                style: TextStyle(color: neo.subtle, fontSize: 13),
              ),
            )
          : hitBlocks.isEmpty && hitTodos.isEmpty
          ? Center(
              child: Text(
                '「$q」は見つかりませんでした',
                style: TextStyle(color: neo.subtle),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                if (hitBlocks.isNotEmpty) ...[
                  SectionLabel('予定', count: hitBlocks.length),
                  for (final b in hitBlocks)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 4, bottom: 4),
                            child: Text(
                              formatDay(b.start),
                              style: TextStyle(fontSize: 12, color: neo.subtle),
                            ),
                          ),
                          EventCard(
                            block: b,
                            now: now,
                            showTime: true,
                            addonIcon: addonById(b.addonId)?.icon,
                            onTap: () {
                              ref
                                  .read(selectedDayProvider.notifier)
                                  .set(b.start);
                              ref
                                  .read(homeTabProvider.notifier)
                                  .set(HomeTab.home);
                              Navigator.of(context).pop();
                            },
                          ),
                        ],
                      ),
                    ),
                ],
                if (hitTodos.isNotEmpty) ...[
                  SectionLabel('タスク', count: hitTodos.length),
                  for (final t in hitTodos)
                    NeoCard(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      onTap: () => showTodoEditor(context, todo: t),
                      child: Row(
                        children: [
                          Icon(
                            t.done
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 22,
                            color: t.done ? neo.subtle : neo.primary,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              t.title,
                              style: TextStyle(
                                fontSize: 15,
                                color: t.done ? neo.subtle : neo.ink,
                              ),
                            ),
                          ),
                          Text(
                            t.done
                                ? '完了'
                                : t.isUnscheduled
                                ? '未配置'
                                : '予定に入れた',
                            style: TextStyle(fontSize: 12, color: neo.subtle),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}
