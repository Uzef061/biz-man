import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../domain/models/purchase.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import 'purchase_return_screen.dart';

class PurchaseDetailScreen extends StatelessWidget {
  const PurchaseDetailScreen({super.key, required this.purchaseId});
  final String purchaseId;

  @override
  Widget build(BuildContext context) {
    final ops = context.watch<OperationsProvider>();
    final cur = context.watch<BusinessProvider>().currency;
    final purchase = ops.purchases.cast<Purchase?>().firstWhere(
          (p) => p?.id == purchaseId,
          orElse: () => null,
        );

    if (purchase == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Purchase Details')),
        body: const Center(child: Text('Purchase not found.')),
      );
    }

    final hasReturnable = purchase.items.any((i) => i.returnableQty > 0);

    return Scaffold(
      appBar: AppBar(title: Text(purchase.referenceNumber)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  purchase.supplierName,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text('Date: ${AppFormatters.date(purchase.purchaseDate)}'),
                Text('Payment: ${purchase.paymentMethod.toUpperCase()} (${purchase.paymentStatus.toUpperCase()})'),
                if (purchase.dueDate != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text('Due Date: ${AppFormatters.date(purchase.dueDate!)}'),
                      if (purchase.isOverdue) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.error.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'OVERDUE',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.error,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: purchase.items
                  .map(
                    (i) => ListTile(
                      title: Text(i.productName),
                      subtitle: Text(
                        '${AppFormatters.number(i.quantity)} ${i.unit} × ${AppFormatters.currency(i.unitCost, currencyCode: cur)}'
                        '${i.returnedQty > 0 ? ' (Returned: ${AppFormatters.number(i.returnedQty)})' : ''}',
                      ),
                      trailing: Text(
                        AppFormatters.currency(i.lineTotal, currencyCode: cur),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              children: [
                _row('Subtotal', AppFormatters.currency(purchase.subtotal, currencyCode: cur)),
                if (purchase.discountAmount > 0)
                  _row('Discount', '-${AppFormatters.currency(purchase.discountAmount, currencyCode: cur)}'),
                if (purchase.taxAmount > 0)
                  _row('Tax', AppFormatters.currency(purchase.taxAmount, currencyCode: cur)),
                const Divider(height: 14),
                _row('Total', AppFormatters.currency(purchase.totalAmount, currencyCode: cur), bold: true),
                _row('Paid', AppFormatters.currency(purchase.paidAmount, currencyCode: cur)),
                _row(
                  'Payable Due',
                  AppFormatters.currency(purchase.dueAmount, currencyCode: cur),
                  color: purchase.dueAmount > 0 ? AppColors.warning : AppColors.success,
                ),
              ],
            ),
          ),
          if (hasReturnable) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => PurchaseReturnScreen(purchase: purchase),
                ),
              ),
              icon: const Icon(Icons.assignment_return_outlined),
              label: const Text('Record Purchase Return (Debit Note)'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(String l, String v, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(l, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}
