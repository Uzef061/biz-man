import 'package:biz_manager/data/database/database_helper.dart';
import 'package:biz_manager/data/repositories/business_repository.dart';
import 'package:biz_manager/data/repositories/productivity_repository.dart';
import 'package:biz_manager/data/services/notification_service.dart';
import 'package:biz_manager/domain/models/productivity.dart';
import 'package:biz_manager/ui/providers/productivity_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class _ScheduledCall {
  _ScheduledCall({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledDate,
    required this.mode,
    required this.matchComponents,
  });

  final int id;
  final String title;
  final String body;
  final tz.TZDateTime scheduledDate;
  final AndroidScheduleMode mode;
  final DateTimeComponents? matchComponents;
}

class _FakeNotificationAdapter implements NotificationPlatformAdapter {
  bool initResult = true;
  bool channelsCreated = false;
  bool notificationsEnabled = true;
  bool grantOnRequest = false;
  bool throwOnInitPermissionPrompt = false;
  bool exactAllowed = true;
  bool grantExactOnRequest = false;
  bool throwExactPlatformException = false;
  bool throwOnSchedule = false;
  int requestPermissionCalls = 0;
  int requestExactCalls = 0;
  int settingsOpenedCalls = 0;
  final List<_ScheduledCall> scheduled = [];
  final List<int> cancelled = [];

  @override
  Future<bool> initialize() async => initResult;

  @override
  Future<void> createChannels() async => channelsCreated = true;

  @override
  Future<bool> areNotificationsEnabled() async => notificationsEnabled;

  @override
  Future<bool> requestNotificationsPermission() async {
    requestPermissionCalls++;
    if (throwOnInitPermissionPrompt) {
      throw PlatformException(code: 'activity_unavailable');
    }
    if (grantOnRequest) notificationsEnabled = true;
    return notificationsEnabled;
  }

  @override
  Future<bool> canScheduleExactNotifications() async => exactAllowed;

  @override
  Future<bool> requestExactAlarmsPermission() async {
    requestExactCalls++;
    if (grantExactOnRequest) exactAllowed = true;
    return exactAllowed;
  }

  @override
  Future<bool> openAppNotificationSettings() async {
    settingsOpenedCalls++;
    return true;
  }

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AndroidScheduleMode androidScheduleMode,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    if (throwOnSchedule) {
      throw StateError('AlarmManager unavailable');
    }
    if (throwExactPlatformException &&
        androidScheduleMode == AndroidScheduleMode.exactAllowWhileIdle) {
      throw PlatformException(code: 'exact_alarms_not_permitted');
    }
    scheduled.add(_ScheduledCall(
      id: id,
      title: title,
      body: body,
      scheduledDate: scheduledDate,
      mode: androidScheduleMode,
      matchComponents: matchDateTimeComponents,
    ));
  }

  @override
  Future<void> cancel(int id) async => cancelled.add(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final fixedNow = DateTime(2026, 12, 28, 10, 0);

  group('Pure scheduling helpers', () {
    test('notificationIdFor is deterministic, positive 31-bit, and distinct', () {
      final a1 = NotificationService.notificationIdFor('rem-abc-123');
      final a2 = NotificationService.notificationIdFor('rem-abc-123');
      final b = NotificationService.notificationIdFor('rem-def-456');

      expect(a1, a2);
      expect(a1, greaterThan(0));
      expect(a1, lessThanOrEqualTo(0x7FFFFFFF));
      expect(a1, isNot(equals(NotificationService.testNotificationId)));
      expect(a1, isNot(equals(b)));
    });

    test('matchComponentsFor maps all supported repeat frequencies', () {
      expect(NotificationService.matchComponentsFor('none'), isNull);
      expect(NotificationService.matchComponentsFor('daily'), DateTimeComponents.time);
      expect(
        NotificationService.matchComponentsFor('weekly'),
        DateTimeComponents.dayOfWeekAndTime,
      );
      expect(
        NotificationService.matchComponentsFor('monthly'),
        DateTimeComponents.dayOfMonthAndTime,
      );
      expect(
        NotificationService.matchComponentsFor('yearly'),
        DateTimeComponents.dateAndTime,
      );
    });

    test('resolveNextFireTime rejects past one-time and advances repeating reminders', () {
      final past = DateTime(2026, 12, 25, 9, 30);
      final future = DateTime(2026, 12, 29, 9, 30);

      expect(
        NotificationService.resolveNextFireTime(future, 'none', now: fixedNow),
        future,
      );
      expect(
        NotificationService.resolveNextFireTime(past, 'none', now: fixedNow),
        isNull,
      );
      expect(
        NotificationService.resolveNextFireTime(past, 'daily', now: fixedNow),
        DateTime(2026, 12, 29, 9, 30),
      );
      expect(
        NotificationService.resolveNextFireTime(past, 'weekly', now: fixedNow),
        DateTime(2027, 1, 1, 9, 30),
      );
      expect(
        NotificationService.resolveNextFireTime(
          DateTime(2026, 10, 31, 9, 0),
          'monthly',
          now: fixedNow,
        ),
        DateTime(2026, 12, 31, 9, 0),
      );
      expect(
        NotificationService.resolveNextFireTime(
          DateTime(2024, 2, 29, 9, 0),
          'yearly',
          now: fixedNow,
        ),
        DateTime(2027, 2, 28, 9, 0),
      );
    });

    test('resolveLocalLocation matches device UTC offset', () {
      tz.initializeTimeZones();
      final now = DateTime.now();
      final loc = NotificationService.resolveLocalLocation(sample: now);
      final sampleTz = tz.TZDateTime.from(now, loc);
      expect(sampleTz.timeZoneOffset, now.timeZoneOffset);
    });
  });

  group('NotificationService lifecycle, permissions & fallback', () {
    test('Early permission prompt failure does not prevent initialization or scheduling', () async {
      final adapter = _FakeNotificationAdapter()..throwOnInitPermissionPrompt = true;
      final svc = NotificationService.forTesting(adapter, clock: () => fixedNow);

      final ok = await svc.initialize(requestPermissionOnInit: true);
      expect(ok, isTrue);
      expect(adapter.channelsCreated, isTrue);

      adapter.throwOnInitPermissionPrompt = false;
      final res = await svc.scheduleReminder(
        id: 42,
        title: 'Check stock',
        body: 'Restock sugar',
        scheduledAt: fixedNow.add(const Duration(hours: 1)),
      );
      expect(res.status, ScheduleStatus.scheduledExact);
      expect(adapter.scheduled.single.mode, AndroidScheduleMode.exactAllowWhileIdle);
    });

    test('Permission denied returns permissionDenied and never calls zonedSchedule', () async {
      final adapter = _FakeNotificationAdapter()
        ..notificationsEnabled = false
        ..grantOnRequest = false;
      final svc = NotificationService.forTesting(adapter, clock: () => fixedNow);

      final res = await svc.scheduleReminder(
        id: 10,
        title: 'Pay rent',
        body: 'Due soon',
        scheduledAt: fixedNow.add(const Duration(hours: 2)),
      );
      expect(res.status, ScheduleStatus.permissionDenied);
      expect(res.isScheduled, isFalse);
      expect(res.needsPermission, isTrue);
      expect(adapter.scheduled, isEmpty);
    });

    test('Permission granted on demand proceeds to schedule', () async {
      final adapter = _FakeNotificationAdapter()
        ..notificationsEnabled = false
        ..grantOnRequest = true;
      final svc = NotificationService.forTesting(adapter, clock: () => fixedNow);

      final res = await svc.scheduleReminder(
        id: 11,
        title: 'Collect payment',
        body: 'Call Rahul',
        scheduledAt: fixedNow.add(const Duration(hours: 2)),
      );
      expect(res.status, ScheduleStatus.scheduledExact);
      expect(adapter.scheduled.length, 1);
    });

    test('Exact alarm denied falls back to inexactAllowWhileIdle honestly', () async {
      final adapter = _FakeNotificationAdapter()..exactAllowed = false;
      final svc = NotificationService.forTesting(adapter, clock: () => fixedNow);

      final res = await svc.scheduleReminder(
        id: 12,
        title: 'Follow up',
        body: 'Invoice #10',
        scheduledAt: fixedNow.add(const Duration(hours: 1)),
      );
      expect(res.status, ScheduleStatus.scheduledInexact);
      expect(res.isScheduled, isTrue);
      expect(res.isExact, isFalse);
      expect(adapter.scheduled.single.mode, AndroidScheduleMode.inexactAllowWhileIdle);
    });

    test('Exact alarm PlatformException retries once with inexact mode', () async {
      final adapter = _FakeNotificationAdapter()
        ..exactAllowed = true
        ..throwExactPlatformException = true;
      final svc = NotificationService.forTesting(adapter, clock: () => fixedNow);

      final res = await svc.scheduleReminder(
        id: 13,
        title: 'Utility bill',
        body: 'Pay electricity',
        scheduledAt: fixedNow.add(const Duration(hours: 1)),
      );
      expect(res.status, ScheduleStatus.scheduledInexact);
      expect(adapter.scheduled.single.mode, AndroidScheduleMode.inexactAllowWhileIdle);
    });

    test('Exception during scheduling returns failed and never reports success', () async {
      final adapter = _FakeNotificationAdapter()..throwOnSchedule = true;
      final svc = NotificationService.forTesting(adapter, clock: () => fixedNow);

      final res = await svc.scheduleReminder(
        id: 14,
        title: 'Test',
        body: 'Body',
        scheduledAt: fixedNow.add(const Duration(hours: 1)),
      );
      expect(res.status, ScheduleStatus.failed);
      expect(res.isScheduled, isFalse);
    });

    test('Past one-time date returns pastDate and skips alarm', () async {
      final adapter = _FakeNotificationAdapter();
      final svc = NotificationService.forTesting(adapter, clock: () => fixedNow);

      final res = await svc.scheduleReminder(
        id: 15,
        title: 'Old reminder',
        body: 'Already passed',
        scheduledAt: fixedNow.subtract(const Duration(minutes: 5)),
      );
      expect(res.status, ScheduleStatus.pastDate);
      expect(adapter.scheduled, isEmpty);
    });

    test('scheduleTestNotification schedules 1 minute ahead with dedicated ID', () async {
      final adapter = _FakeNotificationAdapter()
        ..exactAllowed = false
        ..grantExactOnRequest = true;
      final svc = NotificationService.forTesting(adapter, clock: () => fixedNow);

      final res = await svc.scheduleTestNotification();
      expect(res.status, ScheduleStatus.scheduledExact);
      expect(res.scheduledAt, fixedNow.add(const Duration(minutes: 1)));
      expect(adapter.scheduled.single.id, NotificationService.testNotificationId);
      expect(adapter.requestExactCalls, 1);
    });
  });

  group('ProductivityProvider end-to-end persistence & scheduling', () {
    late Database db;
    late BusinessRepository bizRepo;
    late _FakeNotificationAdapter adapter;
    late NotificationService notifSvc;
    late ProductivityProvider prov;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          singleInstance: false,
          version: 2,
          onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: DatabaseHelper.createSchema,
          onUpgrade: DatabaseHelper.upgradeSchema,
        ),
      );
      DatabaseHelper.instance.setTestDatabase(db);
      bizRepo = BusinessRepository();
      adapter = _FakeNotificationAdapter();
      notifSvc = NotificationService.forTesting(adapter, clock: () => fixedNow);
      prov = ProductivityProvider(
        repository: ProductivityRepository(),
        notificationService: notifSvc,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('Save, toggle repeating, postpone, delete, and startup sync keep alarms accurate', () async {
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u-notif',
        name: 'Notif Shop',
        businessType: 'Retail Shop',
      );

      final reminder = ReminderItem(
        id: 'rem-daily-1',
        businessId: biz.id,
        title: 'Cash count',
        description: 'Count drawer',
        dueAt: fixedNow.add(const Duration(hours: 2)),
        repeatFrequency: 'daily',
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );

      final saveRes = await prov.saveReminder(reminder);
      expect(saveRes.status, ScheduleStatus.scheduledExact);
      final origId = NotificationService.notificationIdFor(reminder.id);
      expect(adapter.scheduled.last.id, origId);
      expect(adapter.scheduled.last.matchComponents, DateTimeComponents.time);

      // Complete repeating reminder -> cancels old, schedules next occurrence
      final outcome = await prov.toggleReminder(biz.id, reminder);
      expect(outcome.nextReminder, isNotNull);
      expect(adapter.cancelled, contains(origId));
      final nextId = NotificationService.notificationIdFor(outcome.nextReminder!.id);
      expect(adapter.scheduled.last.id, nextId);
      expect(outcome.scheduleResult?.isScheduled, isTrue);

      // Simulate app restart startup reconciliation (no permission prompt!)
      adapter.scheduled.clear();
      adapter.requestPermissionCalls = 0;
      await prov.syncScheduledReminders(biz.id);
      expect(adapter.requestPermissionCalls, 0);
      expect(adapter.scheduled.length, 1);
      expect(adapter.scheduled.single.id, nextId);

      // Postpone reschedules to new timestamp
      final postponedTo = fixedNow.add(const Duration(days: 3));
      final postRes = await prov.postponeReminder(biz.id, outcome.nextReminder!, postponedTo);
      expect(postRes.isScheduled, isTrue);
      expect(postRes.scheduledAt, postponedTo);

      // Delete cancels alarm and removes row
      await prov.deleteReminder(biz.id, outcome.nextReminder!.id);
      expect(adapter.cancelled.last, nextId);
    });

    test('Permission denied still persists reminder offline in SQLite', () async {
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u-notif-2',
        name: 'Offline Shop',
        businessType: 'Retail Shop',
      );
      adapter.notificationsEnabled = false;
      adapter.grantOnRequest = false;

      final r = ReminderItem(
        id: 'rem-offline-1',
        businessId: biz.id,
        title: 'Call supplier',
        dueAt: fixedNow.add(const Duration(hours: 3)),
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );

      final res = await prov.saveReminder(r);
      expect(res.status, ScheduleStatus.permissionDenied);
      expect(prov.reminders.any((x) => x.id == 'rem-offline-1'), isTrue);
      expect(adapter.scheduled, isEmpty);
    });
  });
}
