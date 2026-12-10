import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/open_url.dart';
import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import 'addon_request.dart';
import 'store/store_pack_service.dart';

/// 「他のアドオンを探す」：ほしいアドオンを開発者に伝える。
class AddonRequestScreen extends ConsumerStatefulWidget {
  const AddonRequestScreen({super.key});

  @override
  ConsumerState<AddonRequestScreen> createState() => _AddonRequestScreenState();
}

class _AddonRequestScreenState extends ConsumerState<AddonRequestScreen> {
  final _title = TextEditingController();
  final _detail = TextEditingController();
  final _scenes = <String>{};
  bool _busy = false;
  bool _sent = false;

  @override
  void initState() {
    super.initState();
    _title.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    _detail.dispose();
    super.dispose();
  }

  AddonRequest get _request => AddonRequest(
    title: _title.text,
    detail: _detail.text,
    scenes: _scenes.toList(),
  );

  Future<void> _send() async {
    final problem = _request.problem;
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await ref.read(addonRequestServiceProvider).submit(_request);
      if (mounted) setState(() => _sent = true);
    } catch (_) {
      if (mounted) {
        showMessage(context, '送れませんでした。時間をおいてもう一度お試しください');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _reset() => setState(() {
    _title.clear();
    _detail.clear();
    _scenes.clear();
    _sent = false;
  });

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Scaffold(
      appBar: AppBar(title: const Text('他のアドオンを探す')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          if (ref.watch(addonStoreUrlProvider).isNotEmpty)
            const AddonStoreCard(),
          NeoCard(
            color: neo.primarySoft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.extension_rounded, color: neo.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '新しいアドオンを準備しています。\n'
                    'あったら便利なアドオンを教えてください。'
                    '要望の多いものから作っていきます。',
                    style: TextStyle(color: neo.ink, height: 1.6, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          if (_sent) _thanks(neo) else ..._form(neo),
        ],
      ),
    );
  }

  Widget _thanks(NeoColors neo) {
    return NeoCard(
      margin: const EdgeInsets.only(top: 18),
      child: Column(
        children: [
          Icon(Icons.check_circle_rounded, color: neo.primary, size: 44),
          const SizedBox(height: 8),
          Text(
            'ありがとうございます！',
            key: const ValueKey('addon-request-thanks'),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 16,
              color: neo.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '要望を開発者に送りました。',
            style: TextStyle(color: neo.subtle, fontSize: 13),
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _reset, child: const Text('もう1件送る')),
        ],
      ),
    );
  }

  List<Widget> _form(NeoColors neo) {
    final canSend = !_busy && _title.text.trim().isNotEmpty;
    return [
      const SectionLabel('ほしいアドオンを開発者に伝える'),
      TextField(
        key: const ValueKey('addon-request-title'),
        controller: _title,
        maxLength: AddonRequest.maxTitleLength,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'どんなアドオンがほしい？',
          hintText: '例：バイトのシフト表から予定を入れたい',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 6),
      Text('使う場面（いくつでも）', style: TextStyle(color: neo.subtle, fontSize: 12.5)),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final s in addonRequestScenes)
            FilterChip(
              label: Text(s),
              selected: _scenes.contains(s),
              onSelected: (v) =>
                  setState(() => v ? _scenes.add(s) : _scenes.remove(s)),
            ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('addon-request-detail'),
        controller: _detail,
        minLines: 4,
        maxLines: 8,
        maxLength: AddonRequest.maxDetailLength,
        decoration: const InputDecoration(
          labelText: '詳しく（任意）',
          hintText: 'どんな場面で、何ができると嬉しいですか？',
          alignLabelWithHint: true,
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        key: const ValueKey('addon-request-send'),
        onPressed: canSend ? _send : null,
        icon: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.send_rounded),
        label: const Text('開発者に送る'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      ),
      const SizedBox(height: 10),
      Text(
        '・送った内容は開発者だけが読みます。返信はできません。\n'
        '・名前や連絡先など、個人が分かることは書かないでください。',
        style: TextStyle(color: neo.subtle, fontSize: 12, height: 1.6),
      ),
    ];
  }
}

/// アドオンストア（外部サイト）への入口。
class AddonStoreCard extends ConsumerWidget {
  const AddonStoreCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final url = ref.watch(addonStoreUrlProvider);
    return NeoCard(
      key: const ValueKey('addon-store-open'),
      margin: const EdgeInsets.only(bottom: 14),
      onTap: () => openUrl(context, url),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: neo.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.storefront_rounded, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'アドオンストアを見る',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: neo.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'アドオンや予定パックを見て、そのまま追加できます',
                  style: TextStyle(color: neo.subtle, fontSize: 12),
                ),
              ],
            ),
          ),
          Icon(Icons.open_in_new_rounded, color: neo.subtle, size: 20),
        ],
      ),
    );
  }
}
