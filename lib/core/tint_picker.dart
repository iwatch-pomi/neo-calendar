import 'package:material_ui/material_ui.dart';

import 'event_tint.dart';
import 'theme.dart';

/// 予定の色を選ぶ、小さな丸の並び（予定の編集シートで使う）。
class EventTintPicker extends StatelessWidget {
  const EventTintPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final EventTint value;
  final ValueChanged<EventTint> onChanged;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('色', style: TextStyle(fontSize: 12, color: neo.subtle)),
            const SizedBox(width: 8),
            Text(
              value.label,
              key: const ValueKey('block-tint-label'),
              style: TextStyle(
                fontSize: 12,
                color: neo.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in EventTint.values)
              _Dot(
                key: ValueKey('block-tint-${t.name}'),
                tint: t,
                selected: t == value,
                onTap: () => onChanged(t),
              ),
          ],
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({
    super.key,
    required this.tint,
    required this.selected,
    required this.onTap,
  });

  final EventTint tint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final color = tint.color;
    return Semantics(
      button: true,
      selected: selected,
      label: tint.label,
      child: Tooltip(
        message: tint.label,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color ?? neo.flexFill,
                // いつもの色：白（ずらせない）とメインカラーの薄い色（ずらせる）を半分ずつ
                gradient: color == null
                    ? LinearGradient(
                        colors: [
                          neo.card,
                          neo.card,
                          neo.flexFill,
                          neo.flexFill,
                        ],
                        stops: const [0, 0.5, 0.5, 1],
                      )
                    : null,
                border: Border.all(
                  color: selected ? neo.ink : neo.line,
                  width: selected ? 2.5 : 1,
                ),
              ),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: color == null ? neo.ink : Colors.white,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
