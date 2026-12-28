import 'dart:io';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/business_profile.dart';
import '../../domain/models/sale.dart';

class ExportService {
  ExportService._();

  /// Replaces non-ASCII currency symbols (like ₹, रू, €, ৳) with PDF-safe ASCII
  /// labels because built-in Helvetica lacks Unicode currency glyphs offline.
  static String _pdfMoney(double amount, String currencyCode) {
    final code = currencyCode.toUpperCase();
    final safeAmount = amount % 1 == 0
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2);
    return '$code $safeAmount';
  }

  static String _sanitizeForPdf(String text) => text
      .replaceAll('₹', 'INR ')
      .replaceAll('रू', 'NPR ')
      .replaceAll('€', 'EUR ')
      .replaceAll('£', 'GBP ')
      .replaceAll('৳', 'BDT ')
      .replaceAll('•', '-');

  static Future<Uint8List> buildInvoicePdf({
    required BusinessProfile business,
    required Sale sale,
  }) async {
    final doc = pw.Document();
    final cur = business.currency;

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      business.name,
                      style: pw.TextStyle(
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (business.address.isNotEmpty) pw.Text(business.address),
                    if (business.phone.isNotEmpty) pw.Text('Tel: ${business.phone}'),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'INVOICE',
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.deepOrange700,
                      ),
                    ),
                    pw.Text('No: ${sale.invoiceNumber}'),
                    pw.Text('Date: ${AppFormatters.date(sale.saleDate)}'),
                    pw.Text('Payment: ${sale.paymentMethod.toUpperCase()}'),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Divider(),
            pw.SizedBox(height: 8),
            pw.Text(
              'Bill To: ${sale.customerName}',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 14),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
              cellAlignment: pw.Alignment.centerLeft,
              headers: ['Item', 'Qty', 'Price', 'Discount', 'Total'],
              data: sale.items
                  .map((i) => [
                        i.productName,
                        '${AppFormatters.number(i.quantity)} ${i.unit}',
                        _pdfMoney(i.unitPrice, cur),
                        _pdfMoney(i.discount, cur),
                        _pdfMoney(i.lineTotal, cur),
                      ])
                  .toList(),
            ),
            pw.SizedBox(height: 16),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.SizedBox(
                width: 220,
                child: pw.Column(
                  children: [
                    _pdfRow('Subtotal', _pdfMoney(sale.subtotal, cur)),
                    if (sale.discountAmount > 0)
                      _pdfRow('Discount', '-${_pdfMoney(sale.discountAmount, cur)}'),
                    if (sale.taxAmount > 0)
                      _pdfRow('Tax', _pdfMoney(sale.taxAmount, cur)),
                    pw.Divider(),
                    _pdfRow(
                      'Grand Total',
                      _pdfMoney(sale.totalAmount, cur),
                      bold: true,
                    ),
                    _pdfRow('Paid', _pdfMoney(sale.paidAmount, cur)),
                    if (sale.dueAmount > 0)
                      _pdfRow('Balance Due', _pdfMoney(sale.dueAmount, cur), bold: true),
                  ],
                ),
              ),
            ),
            pw.Spacer(),
            pw.Divider(),
            pw.SizedBox(height: 6),
            pw.Center(
              child: pw.Text(
                business.invoiceTerms,
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
              ),
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  static Future<void> printInvoice({
    required BusinessProfile business,
    required Sale sale,
  }) async {
    final bytes = await buildInvoicePdf(business: business, sale: sale);
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  static Future<void> shareInvoicePdf({
    required BusinessProfile business,
    required Sale sale,
  }) async {
    final bytes = await buildInvoicePdf(business: business, sale: sale);
    await Printing.sharePdf(
      bytes: bytes,
      filename: '${sale.invoiceNumber}.pdf',
    );
  }

  static Future<void> printReportTable({
    required String title,
    required String subtitle,
    required List<String> headers,
    required List<List<String>> rows,
    List<String>? footerTotals,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            _sanitizeForPdf(subtitle),
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            headers: headers,
            data: rows.map((r) => r.map(_sanitizeForPdf).toList()).toList(),
          ),
          if (footerTotals != null && footerTotals.isNotEmpty) ...[
            pw.SizedBox(height: 12),
            pw.Divider(),
            for (final line in footerTotals)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 2),
                child: pw.Text(
                  _sanitizeForPdf(line),
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
                ),
              ),
          ],
        ],
      ),
    );
    final bytes = await doc.save();
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  static Future<File> exportCsv({
    required String fileName,
    required List<String> headers,
    required List<List<dynamic>> rows,
    bool share = true,
  }) async {
    final csvData = csv.encode([headers, ...rows]);
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, fileName));
    await file.writeAsString(csvData);
    if (share) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: fileName,
        ),
      );
    }
    return file;
  }

  static pw.Widget _pdfRow(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      fontSize: bold ? 11 : 10,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [pw.Text(label, style: style), pw.Text(value, style: style)],
      ),
    );
  }
}
