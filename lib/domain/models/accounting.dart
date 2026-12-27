class Account {
  const Account({
    required this.id,
    required this.businessId,
    required this.code,
    required this.name,
    required this.type, // asset, liability, equity, revenue, expense
    this.isSystem = false,
    required this.createdAt,
  });

  final String id;
  final String businessId;
  final String code;
  final String name;
  final String type;
  final bool isSystem;
  final DateTime createdAt;

  bool get isDebitNormal => type == 'asset' || type == 'expense';

  factory Account.fromMap(Map<String, dynamic> map) => Account(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        code: map['code'] as String,
        name: map['name'] as String,
        type: map['type'] as String,
        isSystem: (map['is_system'] as int? ?? 0) == 1,
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}

class JournalEntry {
  const JournalEntry({
    required this.id,
    required this.businessId,
    required this.referenceNumber,
    required this.entryDate,
    required this.sourceType,
    required this.sourceId,
    required this.description,
    this.totalDebit = 0,
    this.totalCredit = 0,
    required this.createdAt,
    this.lines = const [],
  });

  final String id;
  final String businessId;
  final String referenceNumber;
  final DateTime entryDate;
  final String sourceType;
  final String sourceId;
  final String description;
  final double totalDebit;
  final double totalCredit;
  final DateTime createdAt;
  final List<LedgerEntry> lines;

  factory JournalEntry.fromMap(
    Map<String, dynamic> map, {
    List<LedgerEntry> lines = const [],
  }) =>
      JournalEntry(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        referenceNumber: map['reference_number'] as String,
        entryDate: DateTime.parse(map['entry_date'] as String),
        sourceType: map['source_type'] as String,
        sourceId: map['source_id'] as String,
        description: map['description'] as String? ?? '',
        totalDebit: (map['total_debit'] as num? ?? 0).toDouble(),
        totalCredit: (map['total_credit'] as num? ?? 0).toDouble(),
        createdAt: DateTime.parse(map['created_at'] as String),
        lines: lines,
      );
}

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.businessId,
    required this.journalEntryId,
    required this.accountCode,
    required this.accountName,
    required this.entryDate,
    required this.referenceNumber,
    required this.debit,
    required this.credit,
    this.partyType,
    this.partyId,
    this.paymentMethod,
    this.description = '',
    this.sourceType = '',
    this.sourceId = '',
    required this.createdAt,
  });

  final String id;
  final String businessId;
  final String journalEntryId;
  final String accountCode;
  final String accountName;
  final DateTime entryDate;
  final String referenceNumber;
  final double debit;
  final double credit;
  final String? partyType;
  final String? partyId;
  final String? paymentMethod;
  final String description;
  final String sourceType;
  final String sourceId;
  final DateTime createdAt;

  factory LedgerEntry.fromMap(Map<String, dynamic> map) => LedgerEntry(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        journalEntryId: map['journal_entry_id'] as String,
        accountCode: map['account_code'] as String,
        accountName: map['account_name'] as String? ?? '',
        entryDate: DateTime.parse(map['entry_date'] as String),
        referenceNumber: map['reference_number'] as String? ?? '',
        debit: (map['debit'] as num? ?? 0).toDouble(),
        credit: (map['credit'] as num? ?? 0).toDouble(),
        partyType: map['party_type'] as String?,
        partyId: map['party_id'] as String?,
        paymentMethod: map['payment_method'] as String?,
        description: map['description'] as String? ?? '',
        sourceType: map['source_type'] as String? ?? '',
        sourceId: map['source_id'] as String? ?? '',
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}

class TrialBalanceRow {
  const TrialBalanceRow({
    required this.accountCode,
    required this.accountName,
    required this.accountType,
    required this.debit,
    required this.credit,
  });

  final String accountCode;
  final String accountName;
  final String accountType;
  final double debit;
  final double credit;
}

class ProfitAndLossReport {
  const ProfitAndLossReport({
    required this.salesRevenue,
    required this.salesReturns,
    required this.otherIncome,
    required this.cogs,
    required this.operatingExpenses,
    required this.expenseBreakdown,
  });

  final double salesRevenue;
  final double salesReturns;
  final double otherIncome;
  final double cogs;
  final double operatingExpenses;
  final Map<String, double> expenseBreakdown;

  double get netRevenue => salesRevenue - salesReturns;
  double get grossProfit => netRevenue - cogs;
  double get netProfit => grossProfit + otherIncome - operatingExpenses;
}

class BalanceSheetReport {
  const BalanceSheetReport({
    required this.assets,
    required this.liabilities,
    required this.equity,
    required this.currentEarnings,
  });

  final Map<String, double> assets;
  final Map<String, double> liabilities;
  final Map<String, double> equity;
  final double currentEarnings;

  double get totalAssets => assets.values.fold<double>(0, (a, b) => a + b);
  double get totalLiabilities => liabilities.values.fold<double>(0, (a, b) => a + b);
  double get totalEquity =>
      equity.values.fold<double>(0, (a, b) => a + b) + currentEarnings;
}

class CashFlowSummary {
  const CashFlowSummary({
    required this.operatingIn,
    required this.operatingOut,
    required this.investingIn,
    required this.investingOut,
    required this.financingIn,
    required this.financingOut,
    required this.cashInHand,
    required this.bankBalance,
  });

  final double operatingIn;
  final double operatingOut;
  final double investingIn;
  final double investingOut;
  final double financingIn;
  final double financingOut;
  final double cashInHand;
  final double bankBalance;

  double get operatingNet => operatingIn - operatingOut;
  double get investingNet => investingIn - investingOut;
  double get financingNet => financingIn - financingOut;
  double get netCashFlow => operatingNet + investingNet + financingNet;
  double get totalLiquid => cashInHand + bankBalance;
}
