import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/services/export_service.dart';
import '../../../domain/models/sale.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import 'sales_return_screen.dart';

class SaleDetailScreen extends StatelessWidget {
  const SaleDetailScreen({super.key, required this.saleId});
  final String saleId;

  @override
  Widget build(BuildContext context) {
    final ops = context.watch<OperationsProvider>();
    final biz = context.watch<BusinessProvider>().profile;
    final cur = biz?.currency ?? 'INR';
    final sale = ops.sales.cast<Sale?>().firstWhere(
          (s) => s?.id == saleId,
          orElse: () => null,
        );

    if (sale == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Invoice Details')),
        body: const Center(child: Text('Invoice not found.')),
      );
    }

    final hasReturnable = sale.items.any((i) => i.returnableQty > 0);

    return Scaffold(
      appBar: AppBar(
        title: Text(sale.invoiceNumber),
        actions: [
          if (biz != null) ...[
            IconButton(
              tooltip: 'Print PDF',
              icon: const Icon(Icons.print_outlined),
              onPressed: () => ExportService.printInvoice(business: biz, sale: sale),
            ),
            IconButton(
              tooltip: 'Share PDF',
              icon: const Icon(Icons.share_outlined),
              onPressed: () => ExportService.shareInvoicePdf(business: biz, sale: sale),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      sale.customerName,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      sale.paymentStatus.toUpperCase(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: sale.dueAmount > 0 ? AppColors.warning : AppColors.success,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Date: ${AppFormatters.dateTime(sale.saleDate)}'),
                Text('Payment Method: ${sale.paymentMethod.toUpperCase()}'),
                if (sale.dueDate != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text('Due Date: ${AppFormatters.date(sale.dueDate!)}'),
                      if (sale.isOverdue) ...[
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
                if (sale.notes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('Notes: ${sale.notes}'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: sale.items
                  .map(
                    (i) => ListTile(
                      title: Text(i.productName,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        '${AppFormatters.number(i.quantity)} ${i.unit} × ${AppFormatters.currency(i.unitPrice, currencyCode: cur)}'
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
                _row('Subtotal', AppFormatters.currency(sale.subtotal, currencyCode: cur)),
                if (sale.discountAmount > 0)
                  _row('Discount', '-${AppFormatters.currency(sale.discountAmount, currencyCode: cur)}'),
                if (sale.taxAmount > 0)
                  _row('Tax', AppFormatters.currency(sale.taxAmount, currencyCode: cur)),
                const Divider(height: 14),
                _row('Total', AppFormatters.currency(sale.totalAmount, currencyCode: cur), bold: true),
                if (sale.storeCreditApplied > 0)
                  _row('Store Credit Applied', AppFormatters.currency(sale.storeCreditApplied, currencyCode: cur)),
                _row('Paid', AppFormatters.currency(sale.paidAmount, currencyCode: cur)),
                _row('Balance Due', AppFormatters.currency(sale.dueAmount, currencyCode: cur)),
                const Divider(height: 14),
                _row(
                  'COGS / Gross Profit',
                  '${AppFormatters.currency(sale.cogsTotal, currencyCode: cur)} / ${AppFormatters.currency(sale.grossProfit, currencyCode: cur)}',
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
                  builder: (_) => SalesReturnScreen(sale: sale),
                ),
              ),
              icon: const Icon(Icons.assignment_return_outlined),
              label: const Text('Record Sales Return (Credit Note)'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(String l, String v, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(l, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
        ],
      ),
    );
  }
}
