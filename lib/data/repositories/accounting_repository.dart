import '../../core/utils/id_generator.dart';
import '../../domain/models/accounting.dart';
import '../database/database_helper.dart';
import '../database/seed_accounts.dart';

class AccountingRepository {
  AccountingRepository({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<List<Account>> getAccounts(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'accounts',
      where: 'business_id = ?',
      whereArgs: [businessId],
      orderBy: 'code ASC',
    );
    return rows.map(Account.fromMap).toList();
  }

  Future<double> getAccountBalance(
    String businessId,
    String accountCode, {
    DateTime? upTo,
  }) async {
    final db = await _dbHelper.database;
    final accRows = await db.query(
      'accounts',
      where: 'business_id = ? AND code = ?',
      whereArgs: [businessId, accountCode],
      limit: 1,
    );
    if (accRows.isEmpty) return 0;
    final type = accRows.first['type'] as String;
    final isDebitNormal = type == 'asset' || type == 'expense';

    final where = upTo != null
        ? 'business_id = ? AND account_code = ? AND entry_date <= ?'
        : 'business_id = ? AND account_code = ?';
    final args = upTo != null
        ? [businessId, accountCode, upTo.toIso8601String()]
        : [businessId, accountCode];

    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(debit), 0) AS dr, COALESCE(SUM(credit), 0) AS cr FROM ledger_entries WHERE $where',
      args,
    );
    final dr = (rows.first['dr'] as num? ?? 0).toDouble();
    final cr = (rows.first['cr'] as num? ?? 0).toDouble();
    return isDebitNormal ? (dr - cr) : (cr - dr);
  }

  Future<List<LedgerEntry>> getGeneralLedger(
    String businessId, {
    String? accountCode,
    DateTime? from,
    DateTime? to,
    int limit = 300,
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (accountCode != null && accountCode.isNotEmpty && accountCode != 'All') {
      where.add('account_code = ?');
      args.add(accountCode);
    }
    if (from != null) {
      where.add('entry_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('entry_date <= ?');
      args.add(to.toIso8601String());
    }
    final rows = await db.query(
      'ledger_entries',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'entry_date DESC, created_at DESC',
      limit: limit,
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  Future<List<JournalEntry>> getJournalEntries(
    String businessId, {
    DateTime? from,
    DateTime? to,
    int limit = 150,
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (from != null) {
      where.add('entry_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('entry_date <= ?');
      args.add(to.toIso8601String());
    }
    final rows = await db.query(
      'journal_entries',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'entry_date DESC, created_at DESC',
      limit: limit,
    );
    final result = <JournalEntry>[];
    for (final r in rows) {
      final lineRows = await db.query(
        'ledger_entries',
        where: 'journal_entry_id = ?',
        whereArgs: [r['id']],
      );
      result.add(JournalEntry.fromMap(
        r,
        lines: lineRows.map(LedgerEntry.fromMap).toList(),
      ));
    }
    return result;
  }

  Future<void> postManualJournalEntry({
    required String businessId,
    required DateTime entryDate,
    required String description,
    required String debitAccountCode,
    required String creditAccountCode,
    required double amount,
    String? idempotencyKey,
  }) async {
    if (amount <= 0) throw ArgumentError('Journal amount must be greater than zero.');
    if (debitAccountCode == creditAccountCode) {
      throw ArgumentError('Debit and credit accounts must differ.');
    }
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'journal_entries',
          columns: ['id'],
          where: 'business_id = ? AND source_type = ? AND source_id = ?',
          whereArgs: [businessId, 'manual_journal', idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) return;
      }
      final seq = await _dbHelper.nextSequence(txn, businessId, 'JRN');
      final ref = IdGenerator.reference('JRN', seq);
      final sourceId = idempotencyKey ?? ref;
      final journalId = await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: ref,
        entryDate: entryDate,
        sourceType: 'manual_journal',
        sourceId: sourceId,
        description: description.trim(),
        lines: [
          JournalLineInput(accountCode: debitAccountCode, debit: amount),
          JournalLineInput(accountCode: creditAccountCode, credit: amount),
        ],
      );
      if (journalId.isNotEmpty) {
        await _dbHelper.enqueueSync(
          txn,
          businessId: businessId,
          entityType: 'journal_entry',
          entityId: journalId,
          operation: 'insert',
          payload: {
            'id': journalId,
            'reference_number': ref,
            'entry_date': entryDate.toIso8601String(),
            'description': description.trim(),
            'debit_account_code': debitAccountCode,
            'credit_account_code': creditAccountCode,
            'amount': amount,
          },
        );
      }
    });
    _dbHelper.notifySyncCommitted(businessId);
  }

  Future<List<TrialBalanceRow>> getTrialBalance(
    String businessId, {
    DateTime? upTo,
  }) async {
    final db = await _dbHelper.database;
    final accounts = await getAccounts(businessId);
    final rows = <TrialBalanceRow>[];

    for (final acc in accounts) {
      final where = upTo != null
          ? 'business_id = ? AND account_code = ? AND entry_date <= ?'
          : 'business_id = ? AND account_code = ?';
      final args = upTo != null
          ? [businessId, acc.code, upTo.toIso8601String()]
          : [businessId, acc.code];
      final res = await db.rawQuery(
        'SELECT COALESCE(SUM(debit), 0) AS dr, COALESCE(SUM(credit), 0) AS cr FROM ledger_entries WHERE $where',
        args,
      );
      final dr = (res.first['dr'] as num? ?? 0).toDouble();
      final cr = (res.first['cr'] as num? ?? 0).toDouble();
      final net = dr - cr;
      if (net.abs() < 0.005) continue;
      rows.add(TrialBalanceRow(
        accountCode: acc.code,
        accountName: acc.name,
        accountType: acc.type,
        debit: net > 0 ? net : 0,
        credit: net < 0 ? net.abs() : 0,
      ));
    }
    return rows;
  }

  Future<ProfitAndLossReport> getProfitAndLoss(
    String businessId, {
    DateTime? from,
    DateTime? to,
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (from != null) {
      where.add('entry_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('entry_date <= ?');
      args.add(to.toIso8601String());
    }

    final rows = await db.rawQuery(
      '''
      SELECT account_code, account_name,
             COALESCE(SUM(debit), 0) AS dr,
             COALESCE(SUM(credit), 0) AS cr
      FROM ledger_entries
      WHERE ${where.join(' AND ')}
      GROUP BY account_code, account_name
      ''',
      args,
    );

    double salesRevenue = 0;
    double salesReturns = 0;
    double otherIncome = 0;
    double cogs = 0;
    double operatingExpenses = 0;
    final expenseBreakdown = <String, double>{};

    for (final r in rows) {
      final code = r['account_code'] as String;
      final name = r['account_name'] as String;
      final dr = (r['dr'] as num? ?? 0).toDouble();
      final cr = (r['cr'] as num? ?? 0).toDouble();

      if (code == SeedAccounts.salesRevenue) {
        salesRevenue += (cr - dr);
      } else if (code == SeedAccounts.salesReturns) {
        salesReturns += (dr - cr);
      } else if (code == SeedAccounts.otherIncome) {
        otherIncome += (cr - dr);
      } else if (code == SeedAccounts.cogs) {
        cogs += (dr - cr);
      } else if (code.startsWith('5')) {
        final exp = dr - cr;
        if (exp.abs() > 0.005) {
          operatingExpenses += exp;
          expenseBreakdown[name] = exp;
        }
      }
    }

    return ProfitAndLossReport(
      salesRevenue: salesRevenue,
      salesReturns: salesReturns,
      otherIncome: otherIncome,
      cogs: cogs,
      operatingExpenses: operatingExpenses,
      expenseBreakdown: expenseBreakdown,
    );
  }

  Future<BalanceSheetReport> getBalanceSheet(
    String businessId, {
    DateTime? asOf,
  }) async {
    final tb = await getTrialBalance(businessId, upTo: asOf);
    final pnl = await getProfitAndLoss(businessId, to: asOf);

    final assets = <String, double>{};
    final liabilities = <String, double>{};
    final equity = <String, double>{};

    for (final row in tb) {
      switch (row.accountType) {
        case 'asset':
          final val = row.debit - row.credit;
          if (val.abs() > 0.005) assets[row.accountName] = val;
          break;
        case 'liability':
          final val = row.credit - row.debit;
          if (val.abs() > 0.005) liabilities[row.accountName] = val;
          break;
        case 'equity':
          final val = row.credit - row.debit;
          if (val.abs() > 0.005) equity[row.accountName] = val;
          break;
      }
    }

    return BalanceSheetReport(
      assets: assets,
      liabilities: liabilities,
      equity: equity,
      currentEarnings: pnl.netProfit,
    );
  }

  Future<CashFlowSummary> getCashFlowSummary(
    String businessId, {
    DateTime? from,
    DateTime? to,
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (from != null) {
      where.add('payment_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('payment_date <= ?');
      args.add(to.toIso8601String());
    }

    final rows = await db.query(
      'payments',
      where: where.join(' AND '),
      whereArgs: args,
    );

    double opIn = 0, opOut = 0, invIn = 0, invOut = 0, finIn = 0, finOut = 0;

    for (final r in rows) {
      final type = r['type'] as String;
      if (type == 'transfer') continue; // Internal transfer is net-zero
      final cat = r['cash_flow_category'] as String? ?? 'operating';
      final amount = (r['amount'] as num).toDouble();
      final toCode = r['to_account_code'] as String?;
      final fromCode = r['from_account_code'] as String?;

      final isInflow = toCode == SeedAccounts.cash ||
          toCode == SeedAccounts.bank ||
          type == 'receipt';
      final isOutflow = fromCode == SeedAccounts.cash ||
          fromCode == SeedAccounts.bank ||
          type == 'payment';

      if (cat == 'investing') {
        if (isInflow && !isOutflow) {
          invIn += amount;
        } else if (isOutflow) {
          invOut += amount;
        }
      } else if (cat == 'financing') {
        if (isInflow && !isOutflow) {
          finIn += amount;
        } else if (isOutflow) {
          finOut += amount;
        }
      } else {
        if (type == 'receipt' && isInflow) {
          opIn += amount;
        } else if (type == 'payment' && isOutflow) {
          opOut += amount;
        }
      }
    }

    final cashBal = await getAccountBalance(businessId, SeedAccounts.cash);
    final bankBal = await getAccountBalance(businessId, SeedAccounts.bank);

    return CashFlowSummary(
      operatingIn: opIn,
      operatingOut: opOut,
      investingIn: invIn,
      investingOut: invOut,
      financingIn: finIn,
      financingOut: finOut,
      cashInHand: cashBal,
      bankBalance: bankBal,
    );
  }
}
