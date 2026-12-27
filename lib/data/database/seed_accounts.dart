/// Standard Chart of Accounts seeded for every business profile.
/// Codes follow conventional double-entry numbering:
/// 1xxx Assets, 2xxx Liabilities, 3xxx Equity, 4xxx Revenue, 5xxx Expenses.
class SeedAccounts {
  SeedAccounts._();

  // Asset codes
  static const String cash = '1000';
  static const String bank = '1010';
  static const String accountsReceivable = '1100';
  static const String inventory = '1200';
  static const String damagedStock = '1210';
  static const String fixedAssets = '1500';

  // Liability codes
  static const String accountsPayable = '2000';
  static const String taxPayable = '2100';
  static const String storeCredit = '2200';
  static const String loansPayable = '2300';

  // Equity codes
  static const String ownerCapital = '3000';
  static const String retainedEarnings = '3100';
  static const String ownerDrawings = '3200';

  // Revenue codes
  static const String salesRevenue = '4000';
  static const String salesReturns = '4100'; // contra-revenue (debit)
  static const String otherIncome = '4200';

  // Expense codes
  static const String cogs = '5000';
  static const String rentExpense = '5100';
  static const String electricityExpense = '5110';
  static const String internetExpense = '5120';
  static const String transportExpense = '5130';
  static const String salariesExpense = '5140';
  static const String maintenanceExpense = '5150';
  static const String packagingExpense = '5160';
  static const String inventoryLoss = '5170';
  static const String otherExpense = '5190';

  static String paymentAccountCode(String paymentMethod) {
    final m = paymentMethod.toLowerCase();
    if (m == 'cash') return cash;
    if (m == 'bank' || m == 'upi' || m == 'card') return bank;
    return cash;
  }

  static String expenseAccountCode(String category) {
    switch (category.toLowerCase()) {
      case 'rent':
        return rentExpense;
      case 'electricity':
        return electricityExpense;
      case 'internet':
        return internetExpense;
      case 'transport':
        return transportExpense;
      case 'salaries':
        return salariesExpense;
      case 'maintenance':
        return maintenanceExpense;
      case 'packaging':
        return packagingExpense;
      default:
        return otherExpense;
    }
  }

  static List<Map<String, dynamic>> defaultAccounts(String businessId) {
    return [
      _acc(businessId, cash, 'Cash in Hand', 'asset', isSystem: true),
      _acc(businessId, bank, 'Bank Account', 'asset', isSystem: true),
      _acc(businessId, accountsReceivable, 'Accounts Receivable', 'asset', isSystem: true),
      _acc(businessId, inventory, 'Inventory (Saleable)', 'asset', isSystem: true),
      _acc(businessId, damagedStock, 'Damaged / Inspection Stock', 'asset', isSystem: true),
      _acc(businessId, fixedAssets, 'Fixed Assets & Equipment', 'asset', isSystem: true),
      _acc(businessId, accountsPayable, 'Accounts Payable', 'liability', isSystem: true),
      _acc(businessId, taxPayable, 'Tax Payable', 'liability', isSystem: true),
      _acc(businessId, storeCredit, 'Store Credit Payable', 'liability', isSystem: true),
      _acc(businessId, loansPayable, 'Loans Payable', 'liability', isSystem: true),
      _acc(businessId, ownerCapital, "Owner's Capital", 'equity', isSystem: true),
      _acc(businessId, retainedEarnings, 'Retained Earnings', 'equity', isSystem: true),
      _acc(businessId, ownerDrawings, 'Owner Drawings', 'equity', isSystem: true),
      _acc(businessId, salesRevenue, 'Sales Revenue', 'revenue', isSystem: true),
      _acc(businessId, salesReturns, 'Sales Returns & Allowances', 'revenue', isSystem: true),
      _acc(businessId, otherIncome, 'Other Income', 'revenue', isSystem: true),
      _acc(businessId, cogs, 'Cost of Goods Sold', 'expense', isSystem: true),
      _acc(businessId, rentExpense, 'Rent Expense', 'expense', isSystem: true),
      _acc(businessId, electricityExpense, 'Electricity Expense', 'expense', isSystem: true),
      _acc(businessId, internetExpense, 'Internet Expense', 'expense', isSystem: true),
      _acc(businessId, transportExpense, 'Transport Expense', 'expense', isSystem: true),
      _acc(businessId, salariesExpense, 'Salaries Expense', 'expense', isSystem: true),
      _acc(businessId, maintenanceExpense, 'Maintenance Expense', 'expense', isSystem: true),
      _acc(businessId, packagingExpense, 'Packaging Expense', 'expense', isSystem: true),
      _acc(businessId, inventoryLoss, 'Inventory Loss / Damage', 'expense', isSystem: true),
      _acc(businessId, otherExpense, 'Other Expenses', 'expense', isSystem: true),
    ];
  }

  static Map<String, dynamic> _acc(
    String businessId,
    String code,
    String name,
    String type, {
    bool isSystem = false,
  }) {
    return {
      'id': '${businessId}_$code',
      'business_id': businessId,
      'code': code,
      'name': name,
      'type': type,
      'is_system': isSystem ? 1 : 0,
      'created_at': DateTime.now().toIso8601String(),
    };
  }

  static const List<String> defaultExpenseCategories = [
    'Rent',
    'Electricity',
    'Internet',
    'Transport',
    'Salaries',
    'Maintenance',
    'Packaging',
    'Other',
  ];

  static const List<String> businessCategories = [
    'Grocery Store',
    'Retail Shop',
    'Clothing Store',
    'Electronics Shop',
    'Pharmacy',
    'Restaurant / Cafe',
    'Service Business',
    'Wholesale / Distribution',
    'General / Other',
  ];

  static List<String> defaultUnitsFor(String businessType) {
    final lower = businessType.toLowerCase();
    if (lower.contains('grocery')) {
      return ['pcs', 'kg', 'g', 'ltr', 'ml', 'pack', 'dozen', 'box'];
    } else if (lower.contains('pharmacy')) {
      return ['strip', 'tablet', 'bottle', 'box', 'pack', 'pcs'];
    } else if (lower.contains('clothing')) {
      return ['pcs', 'pair', 'set', 'meter', 'dozen'];
    } else if (lower.contains('restaurant')) {
      return ['plate', 'portion', 'cup', 'kg', 'ltr', 'pcs'];
    } else if (lower.contains('service')) {
      return ['service', 'hr', 'visit', 'project', 'pcs'];
    }
    return ['pcs', 'box', 'pack', 'kg', 'ltr', 'set', 'unit'];
  }

  static List<String> defaultProductCategoriesFor(String businessType) {
    final lower = businessType.toLowerCase();
    if (lower.contains('grocery')) {
      return ['Grains & Staples', 'Dairy', 'Beverages', 'Snacks', 'Household', 'Other'];
    } else if (lower.contains('pharmacy')) {
      return ['Medicines', 'Supplements', 'Personal Care', 'Medical Devices', 'Other'];
    } else if (lower.contains('clothing')) {
      return ['Men', 'Women', 'Kids', 'Accessories', 'Footwear', 'Other'];
    } else if (lower.contains('electronics')) {
      return ['Mobiles', 'Accessories', 'Computers', 'Appliances', 'Cables', 'Other'];
    } else if (lower.contains('restaurant')) {
      return ['Food', 'Beverages', 'Ingredients', 'Packaging', 'Other'];
    } else if (lower.contains('service')) {
      return ['Services', 'Parts', 'Consumables', 'Other'];
    }
    return ['General', 'Featured', 'Accessories', 'Consumables', 'Other'];
  }
}
