import '../../core/utils/id_generator.dart';
import '../../domain/models/accounting.dart';
import '../../domain/models/party.dart';
import '../../domain/models/payment_record.dart';
import '../database/database_helper.dart';
import '../database/seed_accounts.dart';

class PartyRepository {
  PartyRepository({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<List<Customer>> getCustomers(String businessId, {String? query}) async {
    final db = await _dbHelper.database;
    final where = query != null && query.trim().isNotEmpty
        ? 'business_id = ? AND (name LIKE ? OR phone LIKE ?)'
        : 'business_id = ?';
    final args = query != null && query.trim().isNotEmpty
        ? [businessId, '%${query.trim()}%', '%${query.trim()}%']
        : [businessId];
    final rows = await db.query(
      'customers',
      where: where,
      whereArgs: args,
      orderBy: 'name ASC',
    );
    return rows.map(Customer.fromMap).toList();
  }

  Future<Customer> saveCustomer({
    String? id,
    required String businessId,
    required String name,
    String phone = '',
    String address = '',
    String email = '',
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();

    if (id == null) {
      final customer = Customer(
        id: IdGenerator.newId(),
        businessId: businessId,
        name: name.trim(),
        phone: phone.trim(),
        address: address.trim(),
        email: email.trim(),
        createdAt: now,
        updatedAt: now,
      );
      await db.transaction((txn) async {
        await txn.insert('customers', customer.toMap());
        await _dbHelper.enqueueSync(
          txn,
          businessId: businessId,
          entityType: 'customer',
          entityId: customer.id,
          operation: 'insert',
          payload: customer.toMap(),
        );
      });
      return customer;
    }

    final existingRows =
        await db.query('customers', where: 'id = ?', whereArgs: [id], limit: 1);
    final updated = Customer.fromMap(existingRows.first).copyWith(
      name: name.trim(),
      phone: phone.trim(),
      address: address.trim(),
      email: email.trim(),
      version: (existingRows.first['version'] as int? ?? 1) + 1,
      syncStatus: 'pending',
      updatedAt: now,
    );
    await db.transaction((txn) async {
      await txn.update(
        'customers',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'customer',
        entityId: updated.id,
        operation: 'update',
        payload: updated.toMap(),
        version: updated.version,
      );
    });
    return updated;
  }

  Future<List<Supplier>> getSuppliers(String businessId, {String? query}) async {
    final db = await _dbHelper.database;
    final where = query != null && query.trim().isNotEmpty
        ? 'business_id = ? AND (name LIKE ? OR phone LIKE ?)'
        : 'business_id = ?';
    final args = query != null && query.trim().isNotEmpty
        ? [businessId, '%${query.trim()}%', '%${query.trim()}%']
        : [businessId];
    final rows = await db.query(
      'suppliers',
      where: where,
      whereArgs: args,
      orderBy: 'name ASC',
    );
    return rows.map(Supplier.fromMap).toList();
  }

  Future<Supplier> saveSupplier({
    String? id,
    required String businessId,
    required String name,
    String phone = '',
    String address = '',
    String email = '',
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();

    if (id == null) {
      final supplier = Supplier(
        id: IdGenerator.newId(),
        businessId: businessId,
        name: name.trim(),
        phone: phone.trim(),
        address: address.trim(),
        email: email.trim(),
        createdAt: now,
        updatedAt: now,
      );
      await db.transaction((txn) async {
        await txn.insert('suppliers', supplier.toMap());
        await _dbHelper.enqueueSync(
          txn,
          businessId: businessId,
          entityType: 'supplier',
          entityId: supplier.id,
          operation: 'insert',
          payload: supplier.toMap(),
        );
      });
      return supplier;
    }

    final existingRows =
        await db.query('suppliers', where: 'id = ?', whereArgs: [id], limit: 1);
    final updated = Supplier.fromMap(existingRows.first).copyWith(
      name: name.trim(),
      phone: phone.trim(),
      address: address.trim(),
      email: email.trim(),
      version: (existingRows.first['version'] as int? ?? 1) + 1,
      syncStatus: 'pending',
      updatedAt: now,
    );
    await db.transaction((txn) async {
      await txn.update(
        'suppliers',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'supplier',
        entityId: updated.id,
        operation: 'update',
        payload: updated.toMap(),
        version: updated.version,
      );
    });
    return updated;
  }

  /// Records a payment received from a customer against outstanding dues.
  Future<PaymentRecord> receiveCustomerPayment({
    required String businessId,
    required String customerId,
    required double amount,
    required String paymentMethod,
    required DateTime paymentDate,
    String description = '',
    String? idempotencyKey,
  }) async {
    if (amount <= 0) throw ArgumentError('Payment amount must be greater than zero.');
    final db = await _dbHelper.database;
    final now = DateTime.now();

    return db.transaction((txn) async {
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'payments',
          where: 'id = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) return PaymentRecord.fromMap(dup.first);
      }
      final rows = await txn.query(
        'customers',
        where: 'id = ? AND business_id = ?',
        whereArgs: [customerId, businessId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Customer not found');
      final customer = Customer.fromMap(rows.first);
      if (amount > customer.balanceDue + 0.01) {
        throw StateError(
          'Receipt amount exceeds customer due (${customer.balanceDue.toStringAsFixed(2)}).',
        );
      }
      final seq = await _dbHelper.nextSequence(txn, businessId, 'RCT');
      final ref = IdGenerator.reference('RCT', seq);

      final payment = PaymentRecord(
        id: idempotencyKey ?? IdGenerator.newId(),
        businessId: businessId,
        referenceNumber: ref,
        type: 'receipt',
        amount: amount,
        paymentDate: paymentDate,
        paymentMethod: paymentMethod,
        toAccountCode: SeedAccounts.paymentAccountCode(paymentMethod),
        partyType: 'customer',
        partyId: customer.id,
        partyName: customer.name,
        cashFlowCategory: 'operating',
        description: description.isEmpty ? 'Payment received from ${customer.name}' : description,
        sourceType: 'receipt',
        sourceId: ref,
        createdAt: now,
      );

      await txn.insert('payments', payment.toMap());
      await txn.update(
        'customers',
        {
          'total_paid': customer.totalPaid + amount,
          'balance_due': (customer.balanceDue - amount).clamp(0, double.infinity),
          'version': customer.version + 1,
          'sync_status': 'pending',
          'updated_at': now.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [customer.id],
      );

      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: ref,
        entryDate: paymentDate,
        sourceType: 'receipt',
        sourceId: payment.id,
        description: payment.description,
        lines: [
          JournalLineInput(
            accountCode: SeedAccounts.paymentAccountCode(paymentMethod),
            debit: amount,
            paymentMethod: paymentMethod,
            partyType: 'customer',
            partyId: customer.id,
          ),
          JournalLineInput(
            accountCode: SeedAccounts.accountsReceivable,
            credit: amount,
            paymentMethod: paymentMethod,
            partyType: 'customer',
            partyId: customer.id,
          ),
        ],
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'payment',
        entityId: payment.id,
        operation: 'insert',
        payload: payment.toMap(),
      );
      return payment;
    });
  }

  /// Records a payment made to a supplier against accounts payable.
  Future<PaymentRecord> makeSupplierPayment({
    required String businessId,
    required String supplierId,
    required double amount,
    required String paymentMethod,
    required DateTime paymentDate,
    String description = '',
    String? idempotencyKey,
  }) async {
    if (amount <= 0) throw ArgumentError('Payment amount must be greater than zero.');
    final db = await _dbHelper.database;
    final now = DateTime.now();

    return db.transaction((txn) async {
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'payments',
          where: 'id = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) return PaymentRecord.fromMap(dup.first);
      }
      final rows = await txn.query(
        'suppliers',
        where: 'id = ? AND business_id = ?',
        whereArgs: [supplierId, businessId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Supplier not found');
      final supplier = Supplier.fromMap(rows.first);
      if (amount > supplier.balanceDue + 0.01) {
        throw StateError(
          'Payment amount exceeds supplier due (${supplier.balanceDue.toStringAsFixed(2)}).',
        );
      }
      final seq = await _dbHelper.nextSequence(txn, businessId, 'PAY');
      final ref = IdGenerator.reference('PAY', seq);

      final payment = PaymentRecord(
        id: idempotencyKey ?? IdGenerator.newId(),
        businessId: businessId,
        referenceNumber: ref,
        type: 'payment',
        amount: amount,
        paymentDate: paymentDate,
        paymentMethod: paymentMethod,
        fromAccountCode: SeedAccounts.paymentAccountCode(paymentMethod),
        partyType: 'supplier',
        partyId: supplier.id,
        partyName: supplier.name,
        cashFlowCategory: 'operating',
        description: description.isEmpty ? 'Payment made to ${supplier.name}' : description,
        sourceType: 'payment',
        sourceId: ref,
        createdAt: now,
      );

      await txn.insert('payments', payment.toMap());
      await txn.update(
        'suppliers',
        {
          'total_paid': supplier.totalPaid + amount,
          'balance_due': (supplier.balanceDue - amount).clamp(0, double.infinity),
          'version': supplier.version + 1,
          'sync_status': 'pending',
          'updated_at': now.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [supplier.id],
      );

      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: ref,
        entryDate: paymentDate,
        sourceType: 'payment',
        sourceId: payment.id,
        description: payment.description,
        lines: [
          JournalLineInput(
            accountCode: SeedAccounts.accountsPayable,
            debit: amount,
            paymentMethod: paymentMethod,
            partyType: 'supplier',
            partyId: supplier.id,
          ),
          JournalLineInput(
            accountCode: SeedAccounts.paymentAccountCode(paymentMethod),
            credit: amount,
            paymentMethod: paymentMethod,
            partyType: 'supplier',
            partyId: supplier.id,
          ),
        ],
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'payment',
        entityId: payment.id,
        operation: 'insert',
        payload: payment.toMap(),
      );
      return payment;
    });
  }

  Future<List<LedgerEntry>> getPartyLedger({
    required String businessId,
    required String partyType, // customer | supplier
    required String partyId,
  }) async {
    final db = await _dbHelper.database;
    final controlAccount = partyType == 'customer'
        ? SeedAccounts.accountsReceivable
        : SeedAccounts.accountsPayable;
    final rows = await db.query(
      'ledger_entries',
      where:
          'business_id = ? AND party_type = ? AND party_id = ? AND account_code = ?',
      whereArgs: [businessId, partyType, partyId, controlAccount],
      orderBy: 'entry_date DESC, created_at DESC',
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  Future<List<PaymentRecord>> getPartyPayments({
    required String businessId,
    required String partyType,
    required String partyId,
  }) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'payments',
      where: 'business_id = ? AND party_type = ? AND party_id = ?',
      whereArgs: [businessId, partyType, partyId],
      orderBy: 'payment_date DESC',
    );
    return rows.map(PaymentRecord.fromMap).toList();
  }

  Future<double> getTotalCustomerDues(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(balance_due), 0) AS total FROM customers WHERE business_id = ?',
      [businessId],
    );
    return (rows.first['total'] as num? ?? 0).toDouble();
  }

  Future<double> getTotalSupplierDues(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(balance_due), 0) AS total FROM suppliers WHERE business_id = ?',
      [businessId],
    );
    return (rows.first['total'] as num? ?? 0).toDouble();
  }
}
