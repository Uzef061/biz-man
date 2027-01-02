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
    String notes = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Customer name is required.');
    }
    final db = await _dbHelper.database;
    final now = DateTime.now();

    if (id == null) {
      final customer = Customer(
        id: IdGenerator.newId(),
        businessId: businessId,
        name: cleanName,
        phone: phone.trim(),
        address: address.trim(),
        email: email.trim(),
        notes: notes.trim(),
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
      _dbHelper.notifySyncCommitted(businessId);
      return customer;
    }

    final existingRows = await db.query(
      'customers',
      where: 'id = ? AND business_id = ?',
      whereArgs: [id, businessId],
      limit: 1,
    );
    if (existingRows.isEmpty) throw StateError('Customer not found.');
    // Preserve all historical financial balances; edit profile metadata only.
    final updated = Customer.fromMap(existingRows.first).copyWith(
      name: cleanName,
      phone: phone.trim(),
      address: address.trim(),
      email: email.trim(),
      notes: notes.trim(),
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
    _dbHelper.notifySyncCommitted(businessId);
    return updated;
  }

  /// Deletes a customer only if no financial transactions reference them.
  Future<void> deleteCustomerIfUnused(String businessId, String customerId) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final salesCount = await _count(
        txn,
        'SELECT COUNT(*) FROM sales WHERE business_id = ? AND customer_id = ?',
        [businessId, customerId],
      );
      final returnsCount = await _count(
        txn,
        'SELECT COUNT(*) FROM sales_returns WHERE business_id = ? AND customer_id = ?',
        [businessId, customerId],
      );
      final paymentsCount = await _count(
        txn,
        "SELECT COUNT(*) FROM payments WHERE business_id = ? AND party_type = 'customer' AND party_id = ?",
        [businessId, customerId],
      );
      final ledgerCount = await _count(
        txn,
        "SELECT COUNT(*) FROM ledger_entries WHERE business_id = ? AND party_type = 'customer' AND party_id = ?",
        [businessId, customerId],
      );
      if (salesCount > 0 || returnsCount > 0 || paymentsCount > 0 || ledgerCount > 0) {
        throw StateError(
          'Cannot delete customer with existing financial transactions.',
        );
      }
      final deleted = await txn.delete(
        'customers',
        where: 'id = ? AND business_id = ?',
        whereArgs: [customerId, businessId],
      );
      if (deleted == 0) throw StateError('Customer not found.');
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'customer',
        entityId: customerId,
        operation: 'delete',
        payload: {'id': customerId},
      );
    });
    _dbHelper.notifySyncCommitted(businessId);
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
    String notes = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Supplier name is required.');
    }
    final db = await _dbHelper.database;
    final now = DateTime.now();

    if (id == null) {
      final supplier = Supplier(
        id: IdGenerator.newId(),
        businessId: businessId,
        name: cleanName,
        phone: phone.trim(),
        address: address.trim(),
        email: email.trim(),
        notes: notes.trim(),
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
      _dbHelper.notifySyncCommitted(businessId);
      return supplier;
    }

    final existingRows = await db.query(
      'suppliers',
      where: 'id = ? AND business_id = ?',
      whereArgs: [id, businessId],
      limit: 1,
    );
    if (existingRows.isEmpty) throw StateError('Supplier not found.');
    // Preserve all historical financial balances; edit profile metadata only.
    final updated = Supplier.fromMap(existingRows.first).copyWith(
      name: cleanName,
      phone: phone.trim(),
      address: address.trim(),
      email: email.trim(),
      notes: notes.trim(),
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
    _dbHelper.notifySyncCommitted(businessId);
    return updated;
  }

  /// Deletes a supplier only if no financial transactions reference them.
  Future<void> deleteSupplierIfUnused(String businessId, String supplierId) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final purchasesCount = await _count(
        txn,
        'SELECT COUNT(*) FROM purchases WHERE business_id = ? AND supplier_id = ?',
        [businessId, supplierId],
      );
      final returnsCount = await _count(
        txn,
        'SELECT COUNT(*) FROM purchase_returns WHERE business_id = ? AND supplier_id = ?',
        [businessId, supplierId],
      );
      final paymentsCount = await _count(
        txn,
        "SELECT COUNT(*) FROM payments WHERE business_id = ? AND party_type = 'supplier' AND party_id = ?",
        [businessId, supplierId],
      );
      final ledgerCount = await _count(
        txn,
        "SELECT COUNT(*) FROM ledger_entries WHERE business_id = ? AND party_type = 'supplier' AND party_id = ?",
        [businessId, supplierId],
      );
      if (purchasesCount > 0 ||
          returnsCount > 0 ||
          paymentsCount > 0 ||
          ledgerCount > 0) {
        throw StateError(
          'Cannot delete supplier with existing financial transactions.',
        );
      }
      final deleted = await txn.delete(
        'suppliers',
        where: 'id = ? AND business_id = ?',
        whereArgs: [supplierId, businessId],
      );
      if (deleted == 0) throw StateError('Supplier not found.');
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'supplier',
        entityId: supplierId,
        operation: 'delete',
        payload: {'id': supplierId},
      );
    });
    _dbHelper.notifySyncCommitted(businessId);
  }

  Future<int> _count(dynamic txn, String sql, List<Object?> args) async {
    final rows = await txn.rawQuery(sql, args) as List<Map<String, Object?>>;
    if (rows.isEmpty) return 0;
    return (rows.first.values.first as num? ?? 0).toInt();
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

    final result = await db.transaction((txn) async {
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
    _dbHelper.notifySyncCommitted(businessId);
    return result;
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

    final result = await db.transaction((txn) async {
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
    _dbHelper.notifySyncCommitted(businessId);
    return result;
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
