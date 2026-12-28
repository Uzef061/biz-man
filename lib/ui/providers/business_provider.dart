import 'package:flutter/foundation.dart';
import '../../data/repositories/business_repository.dart';
import '../../data/services/preferences_service.dart';
import '../../domain/models/business_profile.dart';
import '../../domain/models/category_unit.dart';

class BusinessProvider extends ChangeNotifier {
  BusinessProvider({
    BusinessRepository? repository,
    PreferencesService? prefs,
  })  : _repo = repository ?? BusinessRepository(),
        _prefs = prefs ?? PreferencesService.instance;

  final BusinessRepository _repo;
  final PreferencesService _prefs;

  BusinessProfile? _profile;
  List<ProductCategory> _categories = [];
  List<MeasurementUnit> _units = [];
  bool _isLoading = false;
  bool _checked = false;
  int _loadEpoch = 0;

  BusinessProfile? get profile => _profile;
  String? get businessId => _profile?.id;
  String get currency => _profile?.currency ?? 'INR';
  List<ProductCategory> get categories => _categories;
  List<MeasurementUnit> get units => _units;
  bool get isLoading => _isLoading;
  bool get checked => _checked;
  bool get hasBusiness => _profile != null;

  Future<void> loadForUser(String userId) async {
    final epoch = ++_loadEpoch;
    _isLoading = true;
    notifyListeners();
    try {
      final profile = await _repo.getPrimaryBusinessForUser(userId);
      if (epoch != _loadEpoch) return;
      _profile = profile;
      if (profile != null) {
        await _prefs.setActiveBusinessId(profile.id);
        final cats = await _repo.getCategories(profile.id);
        final units = await _repo.getUnits(profile.id);
        if (epoch != _loadEpoch) return;
        _categories = cats;
        _units = units;
      } else {
        await _prefs.setActiveBusinessId(null);
        _categories = [];
        _units = [];
      }
      _checked = true;
    } finally {
      if (epoch == _loadEpoch) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _loadMeta(String bizId) async {
    _categories = await _repo.getCategories(bizId);
    _units = await _repo.getUnits(bizId);
  }

  Future<BusinessProfile> setupBusiness({
    required String ownerUserId,
    required String name,
    required String businessType,
    String ownerName = '',
    String phone = '',
    String address = '',
    String currency = 'INR',
    String financialYear = '2026-27',
    double openingCash = 0,
    double openingBank = 0,
    double defaultTaxPercent = 0,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final created = await _repo.createBusinessProfile(
        ownerUserId: ownerUserId,
        name: name,
        businessType: businessType,
        ownerName: ownerName,
        phone: phone,
        address: address,
        currency: currency,
        financialYear: financialYear,
        openingCash: openingCash,
        openingBank: openingBank,
        defaultTaxPercent: defaultTaxPercent,
      );
      _profile = created;
      _checked = true;
      await _prefs.setActiveBusinessId(created.id);
      await _loadMeta(created.id);
      return created;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateProfile(BusinessProfile updated) async {
    _isLoading = true;
    notifyListeners();
    try {
      _profile = await _repo.updateBusinessProfile(updated);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addCategory(String name) async {
    if (_profile == null) return;
    await _repo.addCategory(_profile!.id, name);
    _categories = await _repo.getCategories(_profile!.id);
    notifyListeners();
  }

  Future<void> addUnit(String name) async {
    if (_profile == null) return;
    await _repo.addUnit(_profile!.id, name);
    _units = await _repo.getUnits(_profile!.id);
    notifyListeners();
  }

  Future<void> loadDemoData() async {
    if (_profile == null) return;
    _isLoading = true;
    notifyListeners();
    try {
      await _repo.loadOptionalDemoData(_profile!.id);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void clear() {
    _loadEpoch++;
    _profile = null;
    _categories = [];
    _units = [];
    _isLoading = false;
    _checked = false;
    notifyListeners();
  }
}
