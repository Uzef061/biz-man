import 'package:flutter/foundation.dart';
import '../../data/repositories/party_repository.dart';
import '../../domain/models/accounting.dart';
import '../../domain/models/party.dart';
import '../../domain/models/payment_record.dart';

class PartyProvider extends ChangeNotifier {
  PartyProvider({PartyRepository? repository})
      : _repo = repository ?? PartyRepository();

  final PartyRepository _repo;

  List<Customer> _customers = [];
  List<Supplier> _suppliers = [];
  double _totalCustomerDues = 0;
  double _totalSupplierDues = 0;
  bool _isLoading = false;
  int _loadEpoch = 0;

  List<Customer> get customers => _customers;
  List<Supplier> get suppliers => _suppliers;
  double get totalCustomerDues => _totalCustomerDues;
  double get totalSupplierDues => _totalSupplierDues;
  bool get isLoading => _isLoading;

  Future<void> load(String businessId, {String? query}) async {
    final epoch = ++_loadEpoch;
    _isLoading = true;
    notifyListeners();
    try {
      final customers = await _repo.getCustomers(businessId, query: query);
      final suppliers = await _repo.getSuppliers(businessId, query: query);
      final custDues = await _repo.getTotalCustomerDues(businessId);
      final supDues = await _repo.getTotalSupplierDues(businessId);
      if (epoch != _loadEpoch) return;
      _customers = customers;
      _suppliers = suppliers;
      _totalCustomerDues = custDues;
      _totalSupplierDues = supDues;
    } finally {
      if (epoch == _loadEpoch) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  void clear() {
    _loadEpoch++;
    _customers = [];
    _suppliers = [];
    _totalCustomerDues = 0;
    _totalSupplierDues = 0;
    _isLoading = false;
    notifyListeners();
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
    final c = await _repo.saveCustomer(
      id: id,
      businessId: businessId,
      name: name,
      phone: phone,
      address: address,
      email: email,
      notes: notes,
    );
    await load(businessId);
    return c;
  }

  Future<void> deleteCustomerIfUnused(String businessId, String customerId) async {
    await _repo.deleteCustomerIfUnused(businessId, customerId);
    await load(businessId);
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
    final s = await _repo.saveSupplier(
      id: id,
      businessId: businessId,
      name: name,
      phone: phone,
      address: address,
      email: email,
      notes: notes,
    );
    await load(businessId);
    return s;
  }

  Future<void> deleteSupplierIfUnused(String businessId, String supplierId) async {
    await _repo.deleteSupplierIfUnused(businessId, supplierId);
    await load(businessId);
  }

  Future<PaymentRecord> receiveCustomerPayment({
    required String businessId,
    required String customerId,
    required double amount,
    required String paymentMethod,
    required DateTime paymentDate,
    String description = '',
    String? idempotencyKey,
  }) async {
    final record = await _repo.receiveCustomerPayment(
      businessId: businessId,
      customerId: customerId,
      amount: amount,
      paymentMethod: paymentMethod,
      paymentDate: paymentDate,
      description: description,
      idempotencyKey: idempotencyKey,
    );
    await load(businessId);
    return record;
  }

  Future<PaymentRecord> makeSupplierPayment({
    required String businessId,
    required String supplierId,
    required double amount,
    required String paymentMethod,
    required DateTime paymentDate,
    String description = '',
    String? idempotencyKey,
  }) async {
    final record = await _repo.makeSupplierPayment(
      businessId: businessId,
      supplierId: supplierId,
      amount: amount,
      paymentMethod: paymentMethod,
      paymentDate: paymentDate,
      description: description,
      idempotencyKey: idempotencyKey,
    );
    await load(businessId);
    return record;
  }

  Future<List<LedgerEntry>> getPartyLedger({
    required String businessId,
    required String partyType,
    required String partyId,
  }) =>
      _repo.getPartyLedger(
        businessId: businessId,
        partyType: partyType,
        partyId: partyId,
      );

  Future<List<PaymentRecord>> getPartyPayments({
    required String businessId,
    required String partyType,
    required String partyId,
  }) =>
      _repo.getPartyPayments(
        businessId: businessId,
        partyType: partyType,
        partyId: partyId,
      );
}
