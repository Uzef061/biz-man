import 'dart:io';
import 'package:biz_manager/core/utils/formatters.dart';
import 'package:biz_manager/data/database/database_helper.dart';
import 'package:biz_manager/data/repositories/business_repository.dart';
import 'package:biz_manager/data/repositories/inventory_repository.dart';
import 'package:biz_manager/data/repositories/transaction_repository.dart';
import 'package:biz_manager/data/services/export_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('NPR Currency Support', () {
    test('AppFormatters exposes NPR with रू symbol without altering existing currencies', () {
      expect(AppFormatters.currencySymbols.containsKey('NPR'), isTrue);
      expect(AppFormatters.currencySymbols['NPR'], 'रू');
      expect(AppFormatters.symbolFor('NPR'), 'रू');
      expect(AppFormatters.symbolFor('npr'), 'रू');

      // Existing currencies remain unchanged
      expect(AppFormatters.symbolFor('INR'), '₹');
      expect(AppFormatters.symbolFor('USD'), '\$');
      expect(AppFormatters.symbolFor('EUR'), '€');
    });

    test('NPR formatting preserves numeric accuracy for integer, decimal, and compact values', () {
      expect(AppFormatters.currency(1250, currencyCode: 'NPR'), 'रू1,250');
      expect(AppFormatters.currency(1250.5, currencyCode: 'NPR'), 'रू1,250.50');
      expect(AppFormatters.currency(0, currencyCode: 'NPR'), 'रू0');
      expect(AppFormatters.compactCurrency(1500, currencyCode: 'NPR'), contains('रू'));
    });

    test('NPR persists across database restart without altering transaction amounts', () async {
      final tempDir = await Directory.systemTemp.createTemp('bizmanager_npr_');
      final dbFile = p.join(tempDir.path, 'npr_persist.db');

      Future<Database> openFileDb() => databaseFactoryFfi.openDatabase(
            dbFile,
            options: OpenDatabaseOptions(
              singleInstance: false,
              version: 2,
              onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
              onCreate: DatabaseHelper.createSchema,
              onUpgrade: DatabaseHelper.upgradeSchema,
            ),
          );

      var db = await openFileDb();
      DatabaseHelper.instance.setTestDatabase(db);

      final bizRepo = BusinessRepository();
      final invRepo = InventoryRepository();
      final txRepo = TransactionRepository();

      // Existing business starts in INR with a recorded sale of 500
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u-npr',
        name: 'Everest Traders',
        businessType: 'Retail Shop',
        currency: 'INR',
        openingCash: 1000,
      );
      final prod = await invRepo.addProduct(
        businessId: biz.id,
        name: 'Tea Pack',
        unit: 'pack',
        purchaseCost: 200,
        sellingPrice: 500,
        openingQty: 10,
      );
      final sale = await txRepo.recordSale(
        businessId: biz.id,
        saleDate: DateTime(2026, 12, 28, 12, 0),
        items: [
          SaleLineDraft(
            productId: prod.id,
            productName: prod.name,
            quantity: 1,
            unit: 'pack',
            unitPrice: 500,
            unitCost: 200,
          ),
        ],
        paidAmount: 500,
        paymentMethod: 'cash',
      );

      // User switches currency setting to NPR
      final updated = biz.copyWith(currency: 'NPR');
      await bizRepo.updateBusinessProfile(updated);

      // Simulate app restart by closing and reopening the SQLite file
      await db.close();
      db = await openFileDb();
      DatabaseHelper.instance.setTestDatabase(db);

      final reloaded = await BusinessRepository().getPrimaryBusinessForUser('u-npr');
      expect(reloaded, isNotNull);
      expect(reloaded!.currency, 'NPR');

      // Transaction amounts remain numerically identical (no conversion)
      final sales = await TransactionRepository().getSales(reloaded.id);
      expect(sales.single.id, sale.id);
      expect(sales.single.totalAmount, 500.0);

      // PDF invoice generation succeeds with NPR currency
      final pdfBytes = await ExportService.buildInvoicePdf(
        business: reloaded,
        sale: sales.single,
      );
      expect(pdfBytes.isNotEmpty, isTrue);

      await db.close();
      await tempDir.delete(recursive: true);
    });
  });
}
