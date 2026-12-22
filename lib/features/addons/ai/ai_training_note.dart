import 'package:material_ui/material_ui.dart';

import '../../../core/open_url.dart';
import '../../../core/theme.dart';

/// Anthropic の商用利用規約（API に適用される）。
/// 「Anthropic may not train models on Customer Content from Services.」の一文が根拠。
const anthropicCommercialTermsUrl =
    'https://www.anthropic.com/legal/commercial-terms';

/// Anthropic による説明（API などの商用サービスのデータを学習に使うか）。
const anthropicTrainingFaqUrl =
    'https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training';

/// 「AIの学習に使われません」を、根拠のページへのリンクと一緒に目立たせる枠。
/// 同意の画面と、AIアシスタントの設定で使う。
class AiTrainingNote extends StatelessWidget {
  const AiTrainingNote({super.key});

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Container(
      key: const ValueKey('ai-training-note'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      decoration: BoxDecoration(
        color: neo.primarySoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: neo.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.verified_user_rounded, color: neo.primary, size: 26),
              const SizedBox(width: 10),
              Expanded(
                // 幅が足りないときは、折り返さずに少し小さくする
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'AIの学習には使われません',
                    style: TextStyle(
                      color: neo.ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'ラボカレは、Anthropic の事業者向けサービス（API）を使っています。'
            'その規約で、送られたデータを AI の学習に使わないと定められています。',
            style: TextStyle(color: neo.ink, fontSize: 13, height: 1.6),
          ),
          const SizedBox(height: 4),
          const _SourceLink(
            key: ValueKey('ai-source-terms'),
            label: '根拠：Anthropic の規約（英語）',
            url: anthropicCommercialTermsUrl,
          ),
          const _SourceLink(
            key: ValueKey('ai-source-faq'),
            label: 'Anthropic の説明ページ（英語）',
            url: anthropicTrainingFaqUrl,
          ),
        ],
      ),
    );
  }
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({super.key, required this.label, required this.url});

  final String label;
  final String url;

  @override
  Widget build(BuildContext context) {
    final color = context.neo.primary;
    return Semantics(
      link: true,
      child: InkWell(
        onTap: () => openUrl(context, url),
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(
            children: [
              Icon(Icons.open_in_new_rounded, size: 15, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                    decorationColor: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
