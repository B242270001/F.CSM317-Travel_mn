// lib/widgets/payment_sheet.dart
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/api_client.dart';
import '../state/subscription.dart';

/// Нэхэмжлэхийн цонх: QR код, дүн, төлөв. QPay-тэй ижил урсгал —
/// хэрэглэгч банкны апп-аар QR уншуулж төлөхөд сервер баталгаажуулна.
/// Сургалтын хувилбарт «Туршилтын банкаар төлөх» товч банкны алхмыг орлоно.
///
/// Төлөгдсөн бол true буцаана.
Future<bool> showPaymentSheet(BuildContext context, Invoice invoice) async {
  final paid = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _PaymentSheet(invoice: invoice),
  );
  return paid ?? false;
}

class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({required this.invoice});

  final Invoice invoice;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  late Invoice _invoice = widget.invoice;
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<Invoice> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await action();
      if (!mounted) return;
      setState(() => _invoice = next);
      if (next.paid) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inv = _invoice;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Нэхэмжлэх', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '${inv.plan.label} багц · ${inv.method.label}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: QrImageView(
                data: inv.qrText,
                size: 180,
                semanticsLabel: 'Төлбөрийн QR код',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              formatPrice(inv.amount),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text('Дугаар: ${inv.id}', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Chip(
              avatar: Icon(
                inv.paid ? Icons.check_circle : Icons.schedule,
                size: 18,
              ),
              label: Text(switch (inv.status) {
                'paid' => 'Төлөгдсөн',
                'expired' => 'Хугацаа дууссан',
                _ => 'Төлбөр хүлээгдэж байна',
              }),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Банкны апп-аар QR кодыг уншуулж төлнө. Сургалтын хувилбарт '
              'доорх товчоор туршилтын банкаар төлнө — бодит мөнгө шилжихгүй.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy || inv.status != 'pending'
                    ? null
                    : () => _run(() => subscription.payInvoice(inv)),
                icon: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.account_balance),
                label: const Text('Туршилтын банкаар төлөх'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _run(() => subscription.checkInvoice(inv)),
                icon: const Icon(Icons.refresh),
                label: const Text('Төлбөр шалгах'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
