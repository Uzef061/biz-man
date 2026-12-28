import 'package:flutter/foundation.dart';
import '../../core/utils/formatters.dart';
import '../../data/database/seed_accounts.dart';
import '../../data/repositories/accounting_repository.dart';
import '../../data/repositories/transaction_repository.dart';
import '../../domain/models/accounting.dart';
import '../../domain/models/expense.dart';
import '../../domain/models/payment_record.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/return_record.dart';
import '../../domain/models/sale.dart';

class OperationsProvider extends ChangeNotifier {
  OperationsProvider({
    TransactionRepository? txRepo,
    AccountingRepository? accRepo,
  })  : _txRepo = txRepo ?? TransactionRepository(),
        _accRepo = accRepo ?? AccountingRepository();

  final TransactionRepository _txRepo;
  final AccountingRepository _accRepo;

  List<Sale> _sales = [];
  List<Purchase> _purchases = [];
  List<SalesReturn> _salesReturns = [];
  List<PurchaseReturn> _purchaseReturns = [];
  List<Expense> _expenses = [];
  List<PaymentRecord> _payments = [];
  List<Account> _accounts = [];

  double _cashInHand = 0;
  double _bankBalance = 0;
  ProfitAndLossReport? _pnlToday;
  ProfitAndLossReport? _pnlAll;
  CashFlowSummary? _cashFlow;
  bool _isLoading = false;
  int _loadEpoch = 0;

  List<Sale> get sales => _sales;
  List<Purchase> get purchases => _purchases;
  List<SalesReturn> get salesReturns => _salesReturns;
  List<PurchaseReturn> get purchaseReturns => _purchaseReturns;
  List<Expense> get expenses => _expenses;
  List<PaymentRecord> get payments => _payments;
  List<Account> get accounts => _accounts;

  double get cashInHand => _cashInHand;
  double get bankBalance => _bankBalance;
  ProfitAndLossReport? get pnlToday => _pnlToday;
  ProfitAndLossReport? get pnlAll => _pnlAll;
  CashFlowSummary? get cashFlow => _cashFlow;
  bool get isLoading => _isLoading;

  double get todaySales {
    final start = AppFormatters.startOfDay(DateTime.now());
    return _sales
        .where((s) => !s.saleDate.isBefore(start))
        .fold(0, (a, b) => a + b.totalAmount);
  }

  double get todayPurchases {
    final start = AppFormatters.startOfDay(DateTime.now());
    return _purchases
        .where((p) => !p.purchaseDate.isBefore(start))
        .fold(0, (a, b) => a + b.totalAmount);
  }

  double get todayExpenses {
    final start = AppFormatters.startOfDay(DateTime.now());
    return _expenses
        .where((e) => !e.isVoided && !e.expenseDate.isBefore(start))
        .fold(0, (a, b) => a + b.amount);
  }

  Future<void> loadAll(String businessId) async {
    final epoch = ++_loadEpoch;
    _isLoading = true;
    notifyListeners();
    try {
      final now = DateTime.now();
      final todayStart = AppFormatters.startOfDay(now);
      final todayEnd = AppFormatters.endOfDay(now);

      final sales = await _txRepo.getSales(businessId);
      final purchases = await _txRepo.getPurchases(businessId);
      final salesReturns = await _txRepo.getSalesReturns(businessId);
      final purchaseReturns = await _txRepo.getPurchaseReturns(businessId);
      final expenses = await _txRepo.getExpenses(businessId);
      final payments = await _txRepo.getPayments(businessId);
      final accounts = await _accRepo.getAccounts(businessId);
      final cashInHand = await _accRepo.getAccountBalance(businessId, SeedAccounts.cash);
      final bankBalance = await _accRepo.getAccountBalance(businessId, SeedAccounts.bank);
      final pnlToday = await _accRepo.getProfitAndLoss(
        businessId,
        from: todayStart,
        to: todayEnd,
      );
      final pnlAll = await _accRepo.getProfitAndLoss(businessId);
      final cashFlow = await _accRepo.getCashFlowSummary(businessId);
      if (epoch != _loadEpoch) return;

      _sales = sales;
      _purchases = purchases;
      _salesReturns = salesReturns;
      _purchaseReturns = purchaseReturns;
      _expenses = expenses;
      _payments = payments;
      _accounts = accounts;
      _cashInHand = cashInHand;
      _bankBalance = bankBalance;
      _pnlToday = pnlToday;
      _pnlAll = pnlAll;
      _cashFlow = cashFlow;
    } finally {
      if (epoch == _loadEpoch) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  void clear() {
    _loadEpoch++;
    _sales = [];
    _purchases = [];
    _salesReturns = [];
    _purchaseReturns = [];
    _expenses = [];
    _payments = [];
    _accounts = [];
    _cashInHand = 0;
    _bankBalance = 0;
    _pnlToday = null;
    _pnlAll = null;
    _cashFlow = null;
    _isLoading = false;
    notifyListeners();
  }

  Future<Sale> recordSale({
    required String businessId,
    String invoicePrefix = 'INV',
    String? customerId,
    String customerName = 'Walk-in Customer',
    required DateTime saleDate,
    required List<SaleLineDraft> items,
    double discountAmount = 0,
    double taxAmount = 0,
    double storeCreditApplied = 0,
    required double paidAmount,
    required String paymentMethod,
    String notes = '',
    DateTime? dueDate,
    String? idempotencyKey,
  }) async {
    final sale = await _txRepo.recordSale(
      businessId: businessId,
      invoicePrefix: invoicePrefix,
      customerId: customerId,
      customerName: customerName,
      saleDate: saleDate,
      items: items,
      discountAmount: discountAmount,
      taxAmount: taxAmount,
      storeCreditApplied: storeCreditApplied,
      paidAmount: paidAmount,
      paymentMethod: paymentMethod,
      notes: notes,
      dueDate: dueDate,
      idempotencyKey: idempotencyKey,
    );
    await loadAll(businessId);
    return sale;
  }

  Future<Purchase> recordPurchase({
    required String businessId,
    String? supplierId,
    String supplierName = 'General Supplier',
    String? customReference,
    required DateTime purchaseDate,
    required List<PurchaseLineDraft> items,
    double discountAmount = 0,
    double taxAmount = 0,
    required double paidAmount,
    required String paymentMethod,
    String notes = '',
    DateTime? dueDate,
    String? idempotencyKey,
  }) async {
    final p = await _txRepo.recordPurchase(
      businessId: businessId,
      supplierId: supplierId,
      supplierName: supplierName,
      customReference: customReference,
      purchaseDate: purchaseDate,
      items: items,
      discountAmount: discountAmount,
      taxAmount: taxAmount,
      paidAmount: paidAmount,
      paymentMethod: paymentMethod,
      notes: notes,
      dueDate: dueDate,
      idempotencyKey: idempotencyKey,
    );
    await loadAll(businessId);
    return p;
  }

  Future<SalesReturn> recordSalesReturn({
    required String businessId,
    required Sale originalSale,
    required List<SalesReturnLineDraft> items,
    required String refundMethod,
    String reason = '',
    String? idempotencyKey,
  }) async {
    final ret = await _txRepo.recordSalesReturn(
      businessId: businessId,
      originalSale: originalSale,
      items: items,
      refundMethod: refundMethod,
      reason: reason,
      idempotencyKey: idempotencyKey,
    );
    await loadAll(businessId);
    return ret;
  }

  Future<PurchaseReturn> recordPurchaseReturn({
    required String businessId,
    required Purchase originalPurchase,
    required List<PurchaseReturnLineDraft> items,
    required String refundMethod,
    String reason = '',
    String? idempotencyKey,
  }) async {
    final ret = await _txRepo.recordPurchaseReturn(
      businessId: businessId,
      originalPurchase: originalPurchase,
      items: items,
      refundMethod: refundMethod,
      reason: reason,
      idempotencyKey: idempotencyKey,
    );
    await loadAll(businessId);
    return ret;
  }

  Future<Expense> recordExpense({
    required String businessId,
    required String category,
    required double amount,
    required DateTime expenseDate,
    required String paymentMethod,
    String description = '',
    String? idempotencyKey,
  }) async {
    final exp = await _txRepo.recordExpense(
      businessId: businessId,
      category: category,
      amount: amount,
      expenseDate: expenseDate,
      paymentMethod: paymentMethod,
      description: description,
      idempotencyKey: idempotencyKey,
    );
    await loadAll(businessId);
    return exp;
  }

  Future<Expense> updateExpenseMetadata({
    required String businessId,
    required String expenseId,
    required String category,
    required DateTime expenseDate,
    String description = '',
    String? idempotencyKey,
  }) async {
    final exp = await _txRepo.updateExpenseMetadata(
      businessId: businessId,
      expenseId: expenseId,
      category: category,
      expenseDate: expenseDate,
      description: description,
      idempotencyKey: idempotencyKey,
    );
    await loadAll(businessId);
    return exp;
  }

  Future<Expense> voidExpense({
    required String businessId,
    required String expenseId,
    String reason = '',
    String? idempotencyKey,
  }) async {
    final exp = await _txRepo.voidExpense(
      businessId: businessId,
      expenseId: expenseId,
      reason: reason,
      idempotencyKey: idempotencyKey,
    );
    await loadAll(businessId);
    return exp;
  }

  Future<void> recordCashFlowEntry({
    required String businessId,
    required String type,
    required double amount,
    required DateTime date,
    required String fromAccountCode,
    required String toAccountCode,
    required String cashFlowCategory,
    String paymentMethod = 'cash',
    String description = '',
    String? idempotencyKey,
  }) async {
    await _txRepo.recordCashFlowEntry(
      businessId: businessId,
      type: type,
      amount: amount,
      date: date,
      fromAccountCode: fromAccountCode,
      toAccountCode: toAccountCode,
      cashFlowCategory: cashFlowCategory,
      paymentMethod: paymentMethod,
      description: description,
      idempotencyKey: idempotencyKey,
    );
    await loadAll(businessId);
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
    await _accRepo.postManualJournalEntry(
      businessId: businessId,
      entryDate: entryDate,
      description: description,
      debitAccountCode: debitAccountCode,
      creditAccountCode: creditAccountCode,
      amount: amount,
      idempotencyKey: idempotencyKey,
    );
    await loadAll(businessId);
  }

  Future<List<LedgerEntry>> getGeneralLedger(
    String businessId, {
    String? accountCode,
    DateTime? from,
    DateTime? to,
  }) =>
      _accRepo.getGeneralLedger(
        businessId,
        accountCode: accountCode,
        from: from,
        to: to,
      );

  Future<List<TrialBalanceRow>> getTrialBalance(String businessId, {DateTime? upTo}) =>
      _accRepo.getTrialBalance(businessId, upTo: upTo);

  Future<ProfitAndLossReport> getProfitAndLoss(
    String businessId, {
    DateTime? from,
    DateTime? to,
  }) =>
      _accRepo.getProfitAndLoss(businessId, from: from, to: to);

  Future<BalanceSheetReport> getBalanceSheet(String businessId, {DateTime? asOf}) =>
      _accRepo.getBalanceSheet(businessId, asOf: asOf);

  Future<CashFlowSummary> getCashFlowSummary(
    String businessId, {
    DateTime? from,
    DateTime? to,
  }) =>
      _accRepo.getCashFlowSummary(businessId, from: from, to: to);
}
