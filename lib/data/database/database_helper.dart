import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../../core/utils/id_generator.dart';

class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();
  static const int _dbVersion = 3;
  static int get schemaVersion => _dbVersion;
  static const String _dbName = 'biz_manager.db';

  Database? _database;

  /// Allows injecting an in-memory or FFI database during automated testing.
  void setTestDatabase(Database db) {
    _database = db;
  }

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) return _database!;
    _database = await _initDb();
    return _database!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, _dbName);
    return openDatabase(
      fullPath,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: createSchema,
      onUpgrade: upgradeSchema,
    );
  }

  /// Safe, additive migration hook for future schema versions so offline user
  /// data is preserved across app updates.
  static Future<void> upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2 && newVersion >= 2) {
      await _addColumnIfMissing(db, 'customers', 'notes', "TEXT NOT NULL DEFAULT ''");
      await _addColumnIfMissing(db, 'suppliers', 'notes', "TEXT NOT NULL DEFAULT ''");
      await _addColumnIfMissing(db, 'sales', 'store_credit_applied', 'REAL NOT NULL DEFAULT 0');
      await _addColumnIfMissing(db, 'expenses', 'is_voided', 'INTEGER NOT NULL DEFAULT 0');
      await _addColumnIfMissing(db, 'expenses', 'void_reason', "TEXT NOT NULL DEFAULT ''");
    }
    if (oldVersion < 3 && newVersion >= 3) {
      await _addColumnIfMissing(db, 'sync_queue', 'next_retry_at', 'TEXT');
      await _createSyncV3Tables(db);
    }
  }

  static Future<void> _createSyncV3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_state (
        business_id TEXT PRIMARY KEY,
        last_pull_cursor TEXT,
        last_push_at TEXT,
        last_backup_at TEXT,
        last_backup_id TEXT,
        device_id TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_conflicts (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        is_financial INTEGER NOT NULL DEFAULT 0,
        local_version INTEGER NOT NULL DEFAULT 1,
        remote_version INTEGER NOT NULL DEFAULT 1,
        local_updated_at TEXT NOT NULL,
        remote_updated_at TEXT NOT NULL,
        local_payload_json TEXT NOT NULL,
        remote_payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'open',
        resolution TEXT,
        created_at TEXT NOT NULL,
        resolved_at TEXT
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_conflicts_biz_status ON sync_conflicts(business_id, status)',
    );
  }

  static Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final exists = info.any((r) => r['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  Future<void> close() async {
    if (_database != null && _database!.isOpen) {
      await _database!.close();
      _database = null;
    }
  }

  static Future<void> createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE users (
        id TEXT PRIMARY KEY,
        is_guest INTEGER NOT NULL DEFAULT 1,
        display_name TEXT,
        email TEXT,
        photo_url TEXT,
        firebase_uid TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE business_profiles (
        id TEXT PRIMARY KEY,
        owner_user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        business_type TEXT NOT NULL,
        owner_name TEXT NOT NULL DEFAULT '',
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        currency TEXT NOT NULL DEFAULT 'INR',
        financial_year TEXT NOT NULL DEFAULT '2026-27',
        opening_cash REAL NOT NULL DEFAULT 0,
        opening_bank REAL NOT NULL DEFAULT 0,
        default_tax_percent REAL NOT NULL DEFAULT 0,
        invoice_prefix TEXT NOT NULL DEFAULT 'INV',
        invoice_terms TEXT NOT NULL DEFAULT 'Thank you for your business!',
        version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE counters (
        business_id TEXT NOT NULL,
        prefix TEXT NOT NULL,
        current_value INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (business_id, prefix)
      )
    ''');

    await db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL,
        UNIQUE(business_id, name)
      )
    ''');

    await db.execute('''
      CREATE TABLE units (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL,
        UNIQUE(business_id, name)
      )
    ''');

    await db.execute('''
      CREATE TABLE products (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        name TEXT NOT NULL,
        sku TEXT NOT NULL DEFAULT '',
        barcode TEXT NOT NULL DEFAULT '',
        category TEXT NOT NULL DEFAULT 'General',
        unit TEXT NOT NULL DEFAULT 'pcs',
        image_path TEXT,
        purchase_cost REAL NOT NULL DEFAULT 0,
        selling_price REAL NOT NULL DEFAULT 0,
        saleable_qty REAL NOT NULL DEFAULT 0,
        damaged_qty REAL NOT NULL DEFAULT 0,
        min_stock_level REAL NOT NULL DEFAULT 5,
        notes TEXT NOT NULL DEFAULT '',
        version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE inventory_movements (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        movement_type TEXT NOT NULL,
        stock_bucket TEXT NOT NULL DEFAULT 'saleable',
        quantity_change REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        balance_after REAL NOT NULL DEFAULT 0,
        reference_type TEXT NOT NULL DEFAULT '',
        reference_id TEXT NOT NULL DEFAULT '',
        notes TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE customers (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        email TEXT NOT NULL DEFAULT '',
        total_purchases REAL NOT NULL DEFAULT 0,
        total_paid REAL NOT NULL DEFAULT 0,
        balance_due REAL NOT NULL DEFAULT 0,
        store_credit REAL NOT NULL DEFAULT 0,
        notes TEXT NOT NULL DEFAULT '',
        version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE suppliers (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        email TEXT NOT NULL DEFAULT '',
        total_purchases REAL NOT NULL DEFAULT 0,
        total_paid REAL NOT NULL DEFAULT 0,
        balance_due REAL NOT NULL DEFAULT 0,
        notes TEXT NOT NULL DEFAULT '',
        version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE sales (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        invoice_number TEXT NOT NULL UNIQUE,
        customer_id TEXT,
        customer_name TEXT NOT NULL DEFAULT 'Walk-in Customer',
        sale_date TEXT NOT NULL,
        subtotal REAL NOT NULL,
        discount_amount REAL NOT NULL DEFAULT 0,
        tax_amount REAL NOT NULL DEFAULT 0,
        total_amount REAL NOT NULL,
        paid_amount REAL NOT NULL DEFAULT 0,
        store_credit_applied REAL NOT NULL DEFAULT 0,
        due_amount REAL NOT NULL DEFAULT 0,
        cogs_total REAL NOT NULL DEFAULT 0,
        payment_method TEXT NOT NULL DEFAULT 'cash',
        payment_status TEXT NOT NULL DEFAULT 'paid',
        notes TEXT NOT NULL DEFAULT '',
        due_date TEXT,
        version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE sale_items (
        id TEXT PRIMARY KEY,
        sale_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        product_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        returned_qty REAL NOT NULL DEFAULT 0,
        unit TEXT NOT NULL DEFAULT 'pcs',
        unit_price REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        discount REAL NOT NULL DEFAULT 0,
        line_total REAL NOT NULL,
        FOREIGN KEY (sale_id) REFERENCES sales(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE purchases (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        reference_number TEXT NOT NULL UNIQUE,
        supplier_id TEXT,
        supplier_name TEXT NOT NULL DEFAULT 'General Supplier',
        purchase_date TEXT NOT NULL,
        subtotal REAL NOT NULL,
        discount_amount REAL NOT NULL DEFAULT 0,
        tax_amount REAL NOT NULL DEFAULT 0,
        total_amount REAL NOT NULL,
        paid_amount REAL NOT NULL DEFAULT 0,
        due_amount REAL NOT NULL DEFAULT 0,
        payment_method TEXT NOT NULL DEFAULT 'cash',
        payment_status TEXT NOT NULL DEFAULT 'paid',
        notes TEXT NOT NULL DEFAULT '',
        due_date TEXT,
        version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE purchase_items (
        id TEXT PRIMARY KEY,
        purchase_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        product_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        returned_qty REAL NOT NULL DEFAULT 0,
        unit TEXT NOT NULL DEFAULT 'pcs',
        unit_cost REAL NOT NULL,
        discount REAL NOT NULL DEFAULT 0,
        line_total REAL NOT NULL,
        FOREIGN KEY (purchase_id) REFERENCES purchases(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE sales_returns (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        credit_note_number TEXT NOT NULL UNIQUE,
        sale_id TEXT NOT NULL,
        invoice_number TEXT NOT NULL,
        customer_id TEXT,
        customer_name TEXT NOT NULL DEFAULT 'Walk-in Customer',
        return_date TEXT NOT NULL,
        total_amount REAL NOT NULL,
        refund_method TEXT NOT NULL,
        reason TEXT NOT NULL DEFAULT '',
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        FOREIGN KEY (sale_id) REFERENCES sales(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE sales_return_items (
        id TEXT PRIMARY KEY,
        sales_return_id TEXT NOT NULL,
        sale_item_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        product_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit_price REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        line_total REAL NOT NULL,
        is_damaged INTEGER NOT NULL DEFAULT 0,
        reason TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (sales_return_id) REFERENCES sales_returns(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE purchase_returns (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        debit_note_number TEXT NOT NULL UNIQUE,
        purchase_id TEXT NOT NULL,
        reference_number TEXT NOT NULL,
        supplier_id TEXT,
        supplier_name TEXT NOT NULL DEFAULT 'General Supplier',
        return_date TEXT NOT NULL,
        total_amount REAL NOT NULL,
        refund_method TEXT NOT NULL,
        reason TEXT NOT NULL DEFAULT '',
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        FOREIGN KEY (purchase_id) REFERENCES purchases(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE purchase_return_items (
        id TEXT PRIMARY KEY,
        purchase_return_id TEXT NOT NULL,
        purchase_item_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        product_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit_cost REAL NOT NULL,
        line_total REAL NOT NULL,
        reason TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (purchase_return_id) REFERENCES purchase_returns(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE expenses (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        reference_number TEXT NOT NULL UNIQUE,
        category TEXT NOT NULL,
        amount REAL NOT NULL,
        expense_date TEXT NOT NULL,
        payment_method TEXT NOT NULL DEFAULT 'cash',
        description TEXT NOT NULL DEFAULT '',
        is_voided INTEGER NOT NULL DEFAULT 0,
        void_reason TEXT NOT NULL DEFAULT '',
        version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE payments (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        reference_number TEXT NOT NULL UNIQUE,
        type TEXT NOT NULL,
        amount REAL NOT NULL,
        payment_date TEXT NOT NULL,
        payment_method TEXT NOT NULL DEFAULT 'cash',
        to_account_code TEXT,
        from_account_code TEXT,
        party_type TEXT,
        party_id TEXT,
        party_name TEXT,
        cash_flow_category TEXT NOT NULL DEFAULT 'operating',
        description TEXT NOT NULL DEFAULT '',
        source_type TEXT NOT NULL DEFAULT '',
        source_id TEXT NOT NULL DEFAULT '',
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE accounts (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        is_system INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        UNIQUE(business_id, code)
      )
    ''');

    await db.execute('''
      CREATE TABLE journal_entries (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        reference_number TEXT NOT NULL,
        entry_date TEXT NOT NULL,
        source_type TEXT NOT NULL,
        source_id TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        total_debit REAL NOT NULL DEFAULT 0,
        total_credit REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ledger_entries (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        journal_entry_id TEXT NOT NULL,
        account_code TEXT NOT NULL,
        account_name TEXT NOT NULL DEFAULT '',
        entry_date TEXT NOT NULL,
        reference_number TEXT NOT NULL DEFAULT '',
        debit REAL NOT NULL DEFAULT 0,
        credit REAL NOT NULL DEFAULT 0,
        party_type TEXT,
        party_id TEXT,
        payment_method TEXT,
        description TEXT NOT NULL DEFAULT '',
        source_type TEXT NOT NULL DEFAULT '',
        source_id TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        FOREIGN KEY (journal_entry_id) REFERENCES journal_entries(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE reminders (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        due_at TEXT NOT NULL,
        priority TEXT NOT NULL DEFAULT 'medium',
        category TEXT NOT NULL DEFAULT 'General',
        linked_type TEXT,
        linked_id TEXT,
        linked_name TEXT,
        repeat_frequency TEXT NOT NULL DEFAULT 'none',
        is_completed INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE notes (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'General',
        is_pinned INTEGER NOT NULL DEFAULT 0,
        linked_type TEXT,
        linked_id TEXT,
        linked_name TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE tasks (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        title TEXT NOT NULL,
        is_completed INTEGER NOT NULL DEFAULT 0,
        task_date TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE notifications (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'reminder',
        is_read INTEGER NOT NULL DEFAULT 0,
        reference_id TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_queue (
        id TEXT PRIMARY KEY,
        business_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        version INTEGER NOT NULL DEFAULT 1,
        status TEXT NOT NULL DEFAULT 'pending',
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        next_retry_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await _createSyncV3Tables(db);

    // Helpful indexes for fast offline lookups
    await db.execute('CREATE INDEX idx_products_biz ON products(business_id)');
    await db.execute('CREATE INDEX idx_movements_prod ON inventory_movements(product_id)');
    await db.execute('CREATE INDEX idx_sales_biz_date ON sales(business_id, sale_date)');
    await db.execute('CREATE INDEX idx_purchases_biz_date ON purchases(business_id, purchase_date)');
    await db.execute('CREATE INDEX idx_expenses_biz_date ON expenses(business_id, expense_date)');
    await db.execute('CREATE INDEX idx_payments_biz_date ON payments(business_id, payment_date)');
    await db.execute('CREATE INDEX idx_ledger_biz_acc ON ledger_entries(business_id, account_code, entry_date)');
    await db.execute('CREATE INDEX idx_ledger_party ON ledger_entries(business_id, party_type, party_id)');
    await db.execute('CREATE INDEX idx_sync_status ON sync_queue(business_id, status)');
  }

  /// Atomically increments and returns the next sequential number for a prefix.
  Future<int> nextSequence(
    DatabaseExecutor txn,
    String businessId,
    String prefix,
  ) async {
    final rows = await txn.query(
      'counters',
      where: 'business_id = ? AND prefix = ?',
      whereArgs: [businessId, prefix],
      limit: 1,
    );
    if (rows.isEmpty) {
      await txn.insert('counters', {
        'business_id': businessId,
        'prefix': prefix,
        'current_value': 1,
      });
      return 1;
    }
    final next = (rows.first['current_value'] as int) + 1;
    await txn.update(
      'counters',
      {'current_value': next},
      where: 'business_id = ? AND prefix = ?',
      whereArgs: [businessId, prefix],
    );
    return next;
  }

  /// Optional post-commit hook invoked strictly after a SQLite transaction
  /// that enqueued sync mutations has committed successfully.
  void Function(String businessId)? onSyncCommitted;

  /// Notifies the active sync listener that local mutations for [businessId]
  /// were committed to `sync_queue`. Never call inside an uncommitted transaction.
  void notifySyncCommitted(String businessId) {
    if (businessId.isEmpty) return;
    onSyncCommitted?.call(businessId);
  }

  /// Queues a mutation for REST API cloud synchronization inside the same tx.
  Future<void> enqueueSync(
    DatabaseExecutor txn, {
    required String businessId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
    int version = 1,
  }) async {
    final now = DateTime.now().toIso8601String();
    await txn.insert('sync_queue', {
      'id': IdGenerator.newId(),
      'business_id': businessId,
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'payload_json': jsonEncode(payload),
      'version': version,
      'status': 'pending',
      'retry_count': 0,
      'last_error': null,
      'created_at': now,
      'updated_at': now,
    });
  }

  /// Creates a strictly balanced double-entry journal entry + ledger lines.
  Future<String> createJournalEntry(
    DatabaseExecutor txn, {
    required String businessId,
    required String referenceNumber,
    required DateTime entryDate,
    required String sourceType,
    required String sourceId,
    required String description,
    required List<JournalLineInput> lines,
  }) async {
    final filtered = lines
        .where((l) => l.debit.abs() > 0.0001 || l.credit.abs() > 0.0001)
        .toList();
    if (filtered.isEmpty) return '';

    final roundedDr = filtered.map((l) => _round2(l.debit)).toList();
    final roundedCr = filtered.map((l) => _round2(l.credit)).toList();
    var totalDebit = _round2(roundedDr.fold<double>(0, (sum, v) => sum + v));
    var totalCredit = _round2(roundedCr.fold<double>(0, (sum, v) => sum + v));

    final diff = _round2(totalDebit - totalCredit);
    if (diff.abs() > 0.02) {
      throw StateError(
        'Unbalanced journal entry ($referenceNumber): DR $totalDebit != CR $totalCredit',
      );
    }
    // Absorb tiny <= 2-cent rounding residuals so ledger SUM(DR) == SUM(CR) exactly.
    if (diff.abs() > 0.0) {
      if (diff > 0) {
        final idx = roundedCr.lastIndexWhere((v) => v > 0);
        if (idx >= 0) {
          roundedCr[idx] = _round2(roundedCr[idx] + diff);
          totalCredit = _round2(totalCredit + diff);
        }
      } else {
        final idx = roundedDr.lastIndexWhere((v) => v > 0);
        if (idx >= 0) {
          roundedDr[idx] = _round2(roundedDr[idx] - diff);
          totalDebit = _round2(totalDebit - diff);
        }
      }
    }

    final accRows = await txn.query(
      'accounts',
      columns: ['code', 'name'],
      where: 'business_id = ?',
      whereArgs: [businessId],
    );
    final accountNames = {
      for (final r in accRows) r['code'] as String: r['name'] as String,
    };

    final now = DateTime.now().toIso8601String();
    final journalId = IdGenerator.newId();
    await txn.insert('journal_entries', {
      'id': journalId,
      'business_id': businessId,
      'reference_number': referenceNumber,
      'entry_date': entryDate.toIso8601String(),
      'source_type': sourceType,
      'source_id': sourceId,
      'description': description,
      'total_debit': totalDebit,
      'total_credit': totalCredit,
      'created_at': now,
    });

    for (var i = 0; i < filtered.length; i++) {
      final line = filtered[i];
      await txn.insert('ledger_entries', {
        'id': IdGenerator.newId(),
        'business_id': businessId,
        'journal_entry_id': journalId,
        'account_code': line.accountCode,
        'account_name': accountNames[line.accountCode] ?? line.accountCode,
        'entry_date': entryDate.toIso8601String(),
        'reference_number': referenceNumber,
        'debit': roundedDr[i],
        'credit': roundedCr[i],
        'party_type': line.partyType,
        'party_id': line.partyId,
        'payment_method': line.paymentMethod,
        'description': line.description ?? description,
        'source_type': sourceType,
        'source_id': sourceId,
        'created_at': now,
      });
    }
    return journalId;
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}

class JournalLineInput {
  const JournalLineInput({
    required this.accountCode,
    this.debit = 0,
    this.credit = 0,
    this.partyType,
    this.partyId,
    this.paymentMethod,
    this.description,
  });

  final String accountCode;
  final double debit;
  final double credit;
  final String? partyType;
  final String? partyId;
  final String? paymentMethod;
  final String? description;
}
