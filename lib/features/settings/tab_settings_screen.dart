import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../home_tabs.dart';

/// 設定の「タブの並び替え」：タブの順番と、出すものを選ぶ。
class TabSettingsScreen extends ConsumerWidget {
  const TabSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final tabs = ref.watch(homeTabsProvider);
    final editor = ref.read(homeTabsEditorProvider);
    final note = TextStyle(fontSize: 12, height: 1.6, color: neo.subtle);

    return Scaffold(
      appBar: AppBar(
        title: const Text('タブの並び替え'),
        actions: [
          TextButton(
            key: const ValueKey('tabs-reset'),
            onPressed: editor.reset,
            child: const Text('初期設定に戻す'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            SectionLabel(
              'タブに出す',
              count: tabs.shown.length,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            ),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: tabs.shown.length,
              onReorderItem: editor.move,
              itemBuilder: (context, i) {
                final tab = tabs.shown[i];
                return _TabRow(
                  key: ValueKey('tab-row-${tab.id}'),
                  tab: tab,
                  leading: tab.required
                      ? Tooltip(
                          message: '${tab.label}は隠せません',
                          child: SizedBox.square(
                            dimension: 48,
                            child: Icon(
                              Icons.lock_outline_rounded,
                              size: 18,
                              color: neo.subtle,
                            ),
                          ),
                        )
                      : IconButton(
                          key: ValueKey('tab-hide-${tab.id}'),
                          tooltip: '${tab.label}を隠す',
                          icon: const Icon(
                            Icons.remove_circle_rounded,
                            color: Color(0xFFD93025),
                          ),
                          onPressed: () => editor.hide(tab),
                        ),
                  trailing: ReorderableDragStartListener(
                    index: i,
                    child: Padding(
                      key: ValueKey('tab-drag-${tab.id}'),
                      padding: const EdgeInsets.all(14),
                      child: Icon(
                        Icons.drag_handle_rounded,
                        color: neo.subtle,
                        semanticLabel: '${tab.label}を並び替える',
                      ),
                    ),
                  ),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text('右の「＝」を上下に動かすと、並び替えられます。', style: note),
            ),
            SectionLabel(
              '隠している画面',
              count: tabs.hidden.length,
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            for (final tab in tabs.hidden)
              _TabRow(
                key: ValueKey('tab-row-${tab.id}'),
                tab: tab,
                leading: IconButton(
                  key: ValueKey('tab-show-${tab.id}'),
                  tooltip: '${tab.label}をタブに出す',
                  icon: Icon(
                    Icons.add_circle_rounded,
                    color: tabs.full ? neo.line : neo.primary,
                  ),
                  onPressed: tabs.full ? null : () => editor.show(tab),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(
                '${tabs.full ? 'タブに出せるのは$maxHomeTabsつまでです。追加するには、先にどれかを隠してください。\n' : ''}'
                '隠した画面は、設定のいちばん上から開けます。\n'
                '予定パック・ルーティン・培養管理は、アドオンをオンにするとここに出ます。',
                key: const ValueKey('tabs-note'),
                style: note,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabRow extends StatelessWidget {
  const _TabRow({
    super.key,
    required this.tab,
    required this.leading,
    this.trailing,
  });

  final HomeTabInfo tab;
  final Widget leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Material(
      color: neo.card,
      shape: Border(bottom: BorderSide(color: neo.grid)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              // 鍵とボタンで大きさが違うので、幅をそろえる
              SizedBox(width: 48, child: Center(child: leading)),
              const SizedBox(width: 4),
              Icon(tab.icon, size: 22, color: neo.ink),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tab.label,
                  style: TextStyle(color: neo.ink, fontWeight: FontWeight.w500),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}
