import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../data/models.dart';
import 'event_card.dart';

/// この長さ以上の隙間は「空き」として行を出す。
const _minGap = Duration(minutes: 30);

sealed class _Entry {
  const _Entry(this.at);
  final DateTime at;
}

class _BlockEntry extends _Entry {
  _BlockEntry(this.block) : super(block.start);
  final Block block;
}

class _GapEntry extends _Entry {
  const _GapEntry(super.at, this.end);
  final DateTime end;
}

class _NowEntry extends _Entry {
  const _NowEntry(super.at);
}

/// 1日の予定を「時刻＋予定カード」で縦に並べるリスト表示。
///
/// 30分以上の隙間には「空き」の行を、今日なら現在時刻の位置に「いま」の線を入れる。
class DayAgenda extends StatelessWidget {
  const DayAgenda({
    super.key,
    required this.day,
    required this.blocks,
    required this.now,
    this.iconFor,
    this.onTapBlock,
    this.onTapGap,
    this.bottomPadding = 120,
  });

  final DateTime day;
  final List<Block> blocks;
  final DateTime now;
  final IconData? Function(Block block)? iconFor;
  final ValueChanged<Block>? onTapBlock;

  /// 空き時間の行をタップしたとき（その開始時刻）。
  final ValueChanged<DateTime>? onTapGap;
  final double bottomPadding;

  List<_Entry> _entries() {
    final sorted = [...blocks]..sort((a, b) => a.start.compareTo(b.start));
    final entries = <_Entry>[];
    DateTime? cursor;
    for (final b in sorted) {
      if (cursor != null && b.start.difference(cursor) >= _minGap) {
        entries.add(_GapEntry(cursor, b.start));
      }
      entries.add(_BlockEntry(b));
      if (cursor == null || b.end.isAfter(cursor)) cursor = b.end;
    }
    if (isSameDay(day, now)) {
      final i = entries.indexWhere((e) => !e.at.isBefore(now));
      entries.insert(i == -1 ? entries.length : i, _NowEntry(now));
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    if (blocks.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomPadding / 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.event_note_outlined, size: 40, color: neo.line),
              const SizedBox(height: 8),
              Text('予定はありません', style: TextStyle(color: neo.subtle)),
              if (onTapGap != null)
                TextButton(
                  onPressed: () => onTapGap!(
                    isSameDay(day, now) ? ceilTo(now) : morningOf(day),
                  ),
                  child: const Text('予定を追加'),
                ),
            ],
          ),
        ),
      );
    }

    final entries = _entries();
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPadding),
      itemCount: entries.length,
      itemBuilder: (context, i) => switch (entries[i]) {
        final _BlockEntry e => _row(
          neo,
          time: hm(e.block.start),
          child: EventCard(
            block: e.block,
            now: now,
            addonIcon: iconFor?.call(e.block),
            onTap: onTapBlock == null ? null : () => onTapBlock!(e.block),
          ),
        ),
        final _GapEntry g => _row(
          neo,
          time: '',
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTapGap == null ? null : () => onTapGap!(g.at),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  Text(
                    '空き ${formatDuration(g.end.difference(g.at))}',
                    style: TextStyle(fontSize: 12.5, color: neo.subtle),
                  ),
                  const Spacer(),
                  if (onTapGap != null)
                    Icon(Icons.add_rounded, size: 18, color: neo.subtle),
                ],
              ),
            ),
          ),
        ),
        final _NowEntry n => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                child: Text(
                  hm(n.at),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: neo.primary,
                  ),
                ),
              ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: neo.primary,
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(child: Container(height: 1.5, color: neo.primary)),
            ],
          ),
        ),
      },
    );
  }

  Widget _row(NeoColors neo, {required String time, required Widget child}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                time,
                style: TextStyle(
                  fontSize: 13,
                  color: neo.subtle,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
