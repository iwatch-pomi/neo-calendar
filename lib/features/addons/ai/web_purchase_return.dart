import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/undo.dart';
import '../store/store_links.dart';
import 'ai_models.dart';
import 'ai_paywall.dart';
import 'ai_providers.dart';
import 'plan_contract.dart';

/// Web 版：Stripe の画面から戻ってきたところ（`/?purchase=…`）の続きを行う。ホーム（サインイン後）を包む。
/// - done      … 支払いが済んだ。プランが使えるようになったことを確かめて知らせる
/// - return    … 契約の管理から戻った。変わったかもしれないので、有料プランの画面を開き直す
/// - cancelled … 申し込みをやめた
///
/// URL は本人も書き換えられるので、これだけでプランを変えることはない（サーバーが Stripe に確かめる）。
class WebPurchaseReturn extends ConsumerStatefulWidget {
  const WebPurchaseReturn({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<WebPurchaseReturn> createState() => _WebPurchaseReturnState();
}

class _WebPurchaseReturnState extends ConsumerState<WebPurchaseReturn> {
  @override
  void initState() {
    super.initState();
    final result = ref.read(pageUriProvider)?.queryParameters['purchase'];
    if (!const ['done', 'return', 'cancelled'].contains(result)) return;
    ref.read(removePageQueryProvider)();
    WidgetsBinding.instance.addPostFrameCallback((_) => _continue(result!));
  }

  Future<void> _continue(String result) async {
    if (!mounted) return;
    switch (result) {
      case 'cancelled':
        showMessage(context, '申し込みをやめました。請求はありません');
      case 'return':
        ref.read(aiStatusNotifierProvider).recheck();
        await openPaywall(context);
      case 'done':
        await _done();
    }
  }

  Future<void> _done() async {
    AiStatus? status;
    try {
      status = await refreshPlanUntil(
        ref.read(aiStatusNotifierProvider),
        tries: 5,
      );
    } catch (_) {
      // 下の「確認しています」を出す
    }
    if (!mounted) return;
    final web = contractHere(status, PlanStore.web);
    if (status != null && status.plan.isPaid && web != null) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${web.plan.label}プランになりました'),
          content: const Text(
            'Googleカレンダー連携などの機能は、「アドオン」でオンにすると使えます。\n\n'
            '同じアカウントでサインインすれば、iPhone のアプリでも使えます（もう一度の購入はいりません）。',
            style: TextStyle(height: 1.6),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('はじめる'),
            ),
          ],
        ),
      );
      return;
    }
    // ほかで契約中だったときは、サーバーが Web の分を返金して取り消す
    final other = contractElsewhere(status, PlanStore.web);
    showMessage(
      context,
      other != null
          ? '${storeLabel(other.store, here: PlanStore.web)} で契約中のため、Web の申し込みは取り消されます（お支払いは返金されます）'
          : 'お支払いを確認しています。少し待ってから「設定」＞「有料プラン」をご確認ください',
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
