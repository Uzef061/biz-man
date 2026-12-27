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

  List<Customer> get customers => _customers;
  List<Supplier> get suppliers => _suppliers;
  double get totalCustomerDues => _totalCustomerDues;
  double get totalSupplierDues => _totalSupplierDues;
  bool get isLoading => _isLoading;

  Future<void> load(String businessId, {String? query}) async {
    _isLoading = true;
    notifyListeners();
    try {
      _customers = await _repo.getCustomers(businessId, query: query);
      _suppliers = await _repo.getSuppliers(businessId, query: query);
      _totalCustomerDues = await _repo.getTotalCustomerDues(businessId);
      _totalSupplierDues = await _repo.getTotalSupplierDues(businessId);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Customer> saveCustomer({
    String? id,
    required String businessId,
    required String name,
    String phone = '',
    String address = '',
    String email = '',
  }) async {
    final c = await _repo.saveCustomer(
      id: id,
      businessId: businessId,
      name: name,
      phone: phone,
      address: address,
      email: email,
    );
    await load(businessId);
    return c;
  }

  Future<Supplier> saveSupplier({
    String? id,
    required String businessId,
    required String name,
    String phone = '',
    String address = '',
    String email = '',
  }) async {
    final s = await _repo.saveSupplier(
      id: id,
      businessId: businessId,
      name: name,
      phone: phone,
      address: address,
      email: email,
    );
    await load(businessId);
    return s;
  }

  Future<PaymentRecord> receiveCustomerPayment({
    required String businessId,
    required String customerId,
    required double amount,
    required String paymentMethod,
    required DateTime paymentDate,
    String description = '',
  }) async {
    final record = await _repo.receiveCustomerPayment(
      businessId: businessId,
      customerId: customerId,
      amount: amount,
      paymentMethod: paymentMethod,
      paymentDate: paymentDate,
      description: description,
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
  }) async {
    final record = await _repo.makeSupplierPayment(
      businessId: businessId,
      supplierId: supplierId,
      amount: amount,
      paymentMethod: paymentMethod,
      paymentDate: paymentDate,
      description: description,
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
