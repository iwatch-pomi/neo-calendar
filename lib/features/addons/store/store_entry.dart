import 'package:material_ui/material_ui.dart';

import '../../../core/open_url.dart';
import '../../../core/theme.dart';

/// 見出しの右に置く、アドオンストアを開くボタン（メインカラーの薄い塗りで目立たせる）。
class StoreButton extends StatelessWidget {
  const StoreButton({super.key, required this.url, this.label = 'ストア'});

  final String url;
  final String label;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: FilledButton.tonalIcon(
        onPressed: () => openUrl(context, url),
        style: FilledButton.styleFrom(
          backgroundColor: neo.primarySoft,
          foregroundColor: neo.primary,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          visualDensity: VisualDensity.compact,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
        icon: const Icon(Icons.storefront_rounded, size: 18),
        label: Text(label),
      ),
    );
  }
}

/// 一覧の下などに置く、アドオンストアへの案内（押すとストアが開く）。
class StoreBanner extends StatelessWidget {
  const StoreBanner({
    super.key,
    required this.url,
    required this.title,
    required this.subtitle,
  });

  final String url;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Material(
      color: neo.primarySoft,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openUrl(context, url),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: neo.primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.storefront_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: neo.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(color: neo.subtle, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '見る',
                style: TextStyle(
                  color: neo.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: neo.primary),
            ],
          ),
        ),
      ),
    );
  }
}
