import 'package:flutter/foundation.dart';
import '../../data/repositories/productivity_repository.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/preferences_service.dart';
import '../../domain/models/party.dart';
import '../../domain/models/product.dart';
import '../../domain/models/productivity.dart';

class ProductivityProvider extends ChangeNotifier {
  ProductivityProvider({
    ProductivityRepository? repository,
    NotificationService? notificationService,
    PreferencesService? prefs,
  })  : _repo = repository ?? ProductivityRepository(),
        _notifService = notificationService ?? NotificationService.instance,
        _prefs = prefs ?? PreferencesService.instance;

  final ProductivityRepository _repo;
  final NotificationService _notifService;
  final PreferencesService _prefs;

  List<ReminderItem> _reminders = [];
  List<NoteItem> _notes = [];
  List<TaskItem> _tasks = [];
  List<AppNotification> _notifications = [];
  bool _isLoading = false;
  int _loadEpoch = 0;

  List<ReminderItem> get reminders => _reminders;
  List<ReminderItem> get upcomingReminders =>
      _reminders.where((r) => !r.isCompleted).take(5).toList();
  List<NoteItem> get notes => _notes;
  List<TaskItem> get tasks => _tasks;
  List<AppNotification> get notifications => _notifications;
  int get unreadCount => _notifications.where((n) => !n.isRead).length;
  bool get isLoading => _isLoading;

  Future<void> load(String businessId, {String? noteQuery}) async {
    final epoch = ++_loadEpoch;
    _isLoading = true;
    notifyListeners();
    try {
      final reminders = await _repo.getReminders(businessId);
      final notes = await _repo.getNotes(businessId, query: noteQuery);
      final tasks = await _repo.getTasks(businessId);
      final notifs = await _repo.getNotifications(businessId);
      if (epoch != _loadEpoch) return;
      _reminders = reminders;
      _notes = notes;
      _tasks = tasks;
      _notifications = notifs;
    } finally {
      if (epoch == _loadEpoch) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  void clear() {
    _loadEpoch++;
    _reminders = [];
    _notes = [];
    _tasks = [];
    _notifications = [];
    _isLoading = false;
    notifyListeners();
  }

  Future<void> saveReminder(ReminderItem item, {bool isNew = true}) async {
    await _repo.saveReminder(item, isNew: isNew);
    final enabled = await _prefs.getNotificationsEnabled();
    if (enabled && !item.isCompleted) {
      await _notifService.scheduleReminder(
        id: item.id.hashCode.abs() % 100000,
        title: item.title,
        body: item.description.isEmpty ? 'Business reminder due' : item.description,
        scheduledAt: item.dueAt,
      );
    }
    await load(item.businessId);
  }

  Future<ReminderItem?> toggleReminder(String businessId, ReminderItem item) async {
    final completing = !item.isCompleted;
    ReminderItem? nextScheduled;
    if (completing) {
      nextScheduled = await _repo.completeAndRescheduleReminder(item);
      await _notifService.cancel(item.id.hashCode.abs() % 100000);
      if (nextScheduled != null) {
        final enabled = await _prefs.getNotificationsEnabled();
        if (enabled) {
          await _notifService.scheduleReminder(
            id: nextScheduled.id.hashCode.abs() % 100000,
            title: nextScheduled.title,
            body: nextScheduled.description.isEmpty
                ? 'Repeating reminder due'
                : nextScheduled.description,
            scheduledAt: nextScheduled.dueAt,
          );
        }
      }
    } else {
      await _repo.toggleReminderCompleted(item.id, false);
    }
    await load(businessId);
    return nextScheduled;
  }

  Future<void> postponeReminder(
    String businessId,
    ReminderItem item,
    DateTime newDueAt,
  ) async {
    await _repo.postponeReminder(item.id, newDueAt);
    final enabled = await _prefs.getNotificationsEnabled();
    if (enabled) {
      await _notifService.scheduleReminder(
        id: item.id.hashCode.abs() % 100000,
        title: item.title,
        body: item.description.isEmpty ? 'Postponed reminder due' : item.description,
        scheduledAt: newDueAt,
      );
    }
    await load(businessId);
  }

  Future<void> deleteReminder(String businessId, String id) async {
    await _notifService.cancel(id.hashCode.abs() % 100000);
    await _repo.deleteReminder(id);
    await load(businessId);
  }

  Future<void> saveNote(NoteItem note, {bool isNew = true}) async {
    await _repo.saveNote(note, isNew: isNew);
    await load(note.businessId);
  }

  Future<void> deleteNote(String businessId, String id) async {
    await _repo.deleteNote(id);
    await load(businessId);
  }

  Future<void> addTask(String businessId, String title) async {
    await _repo.addTask(businessId, title);
    await load(businessId);
  }

  Future<void> toggleTask(String businessId, String id, bool completed) async {
    await _repo.toggleTask(id, completed);
    await load(businessId);
  }

  Future<void> deleteTask(String businessId, String id) async {
    await _repo.deleteTask(id);
    await load(businessId);
  }

  /// Generates real local alerts for low stock and outstanding dues.
  Future<void> refreshSmartAlerts({
    required String businessId,
    required List<Product> lowStockProducts,
    required List<Customer> customers,
    required List<Supplier> suppliers,
  }) async {
    final lowEnabled = await _prefs.getLowStockAlerts();
    final dueEnabled = await _prefs.getDueAlerts();

    if (lowEnabled) {
      for (final p in lowStockProducts.take(10)) {
        await _repo.addNotification(
          businessId: businessId,
          title: 'Low stock: ${p.name}',
          body: 'Only ${p.saleableQty} ${p.unit} left (min ${p.minStockLevel}).',
          type: 'low_stock',
          referenceId: p.id,
        );
      }
    }
    if (dueEnabled) {
      for (final c in customers.where((c) => c.balanceDue > 0).take(10)) {
        await _repo.addNotification(
          businessId: businessId,
          title: 'Customer due: ${c.name}',
          body: 'Outstanding balance of ${c.balanceDue.toStringAsFixed(2)}.',
          type: 'customer_due',
          referenceId: c.id,
        );
      }
      for (final s in suppliers.where((s) => s.balanceDue > 0).take(10)) {
        await _repo.addNotification(
          businessId: businessId,
          title: 'Supplier payable: ${s.name}',
          body: 'Payable balance of ${s.balanceDue.toStringAsFixed(2)}.',
          type: 'supplier_due',
          referenceId: s.id,
        );
      }
    }
    _notifications = await _repo.getNotifications(businessId);
    notifyListeners();
  }

  Future<void> addSyncNotification({
    required String businessId,
    required bool success,
    required String message,
  }) async {
    await _repo.addNotification(
      businessId: businessId,
      title: success ? 'Cloud sync complete' : 'Sync status',
      body: message,
      type: 'sync',
    );
    _notifications = await _repo.getNotifications(businessId);
    notifyListeners();
  }

  Future<void> markRead(String businessId, String id) async {
    await _repo.markNotificationRead(id);
    _notifications = await _repo.getNotifications(businessId);
    notifyListeners();
  }

  Future<void> markAllRead(String businessId) async {
    await _repo.markAllNotificationsRead(businessId);
    _notifications = await _repo.getNotifications(businessId);
    notifyListeners();
  }
}
