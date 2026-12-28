import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

enum ScheduleStatus {
  scheduledExact,
  scheduledInexact,
  permissionDenied,
  disabled,
  pastDate,
  failed,
}

class ScheduleResult {
  const ScheduleResult({
    required this.status,
    required this.message,
    this.scheduledAt,
  });

  final ScheduleStatus status;
  final String message;
  final DateTime? scheduledAt;

  bool get isScheduled =>
      status == ScheduleStatus.scheduledExact ||
      status == ScheduleStatus.scheduledInexact;

  bool get isExact => status == ScheduleStatus.scheduledExact;

  bool get needsPermission => status == ScheduleStatus.permissionDenied;
}

/// Platform abstraction so notification scheduling, permission handling,
/// and exact-alarm fallback logic are fully unit-testable without an Android
/// emulator or device.
abstract class NotificationPlatformAdapter {
  Future<bool> initialize();
  Future<void> createChannels();
  Future<bool> areNotificationsEnabled();
  Future<bool> requestNotificationsPermission();
  Future<bool> canScheduleExactNotifications();
  Future<bool> requestExactAlarmsPermission();
  Future<bool> openAppNotificationSettings();
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  });
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AndroidScheduleMode androidScheduleMode,
    DateTimeComponents? matchDateTimeComponents,
  });
  Future<void> cancel(int id);
}

class _FlutterLocalNotificationsAdapter implements NotificationPlatformAdapter {
  _FlutterLocalNotificationsAdapter() : _plugin = FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const AndroidNotificationChannel _alertsChannel =
      AndroidNotificationChannel(
    NotificationService.alertsChannelId,
    'BizManager Alerts',
    description: 'Low stock, payment dues, and sync alerts',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );

  static const AndroidNotificationChannel _remindersChannel =
      AndroidNotificationChannel(
    NotificationService.remindersChannelId,
    'BizManager Reminders',
    description: 'Offline scheduled business reminders',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> initialize() async {
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );
    final result = await _plugin.initialize(settings: settings);
    return result ?? true;
  }

  @override
  Future<void> createChannels() async {
    final android = _android;
    if (android == null) return;
    await android.createNotificationChannel(_alertsChannel);
    await android.createNotificationChannel(_remindersChannel);
  }

  @override
  Future<bool> areNotificationsEnabled() async {
    final android = _android;
    if (android == null) return true;
    return await android.areNotificationsEnabled() ?? true;
  }

  @override
  Future<bool> requestNotificationsPermission() async {
    final android = _android;
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      return await ios.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    return true;
  }

  @override
  Future<bool> canScheduleExactNotifications() async {
    final android = _android;
    if (android == null) return true;
    return await android.canScheduleExactNotifications() ?? false;
  }

  @override
  Future<bool> requestExactAlarmsPermission() async {
    final android = _android;
    if (android == null) return true;
    return await android.requestExactAlarmsPermission() ?? false;
  }

  @override
  Future<bool> openAppNotificationSettings() async {
    final android = _android;
    if (android != null) {
      return await android.openAppNotificationSettings() ?? false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      return await ios.openAppNotificationSettings() ?? false;
    }
    return false;
  }

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        NotificationService.alertsChannelId,
        'BizManager Alerts',
        channelDescription: 'Low stock, payment dues, and sync alerts',
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        icon: '@mipmap/ic_launcher',
      ),
      iOS: DarwinNotificationDetails(),
    );
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AndroidScheduleMode androidScheduleMode,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        NotificationService.remindersChannelId,
        'BizManager Reminders',
        channelDescription: 'Offline scheduled business reminders',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        playSound: true,
        enableVibration: true,
        icon: '@mipmap/ic_launcher',
      ),
      iOS: DarwinNotificationDetails(),
    );
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: scheduledDate,
      notificationDetails: details,
      androidScheduleMode: androidScheduleMode,
      matchDateTimeComponents: matchDateTimeComponents,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);
}

class NotificationService {
  NotificationService._(this._adapter);

  @visibleForTesting
  factory NotificationService.forTesting(
    NotificationPlatformAdapter adapter, {
    DateTime Function()? clock,
  }) {
    final svc = NotificationService._(adapter);
    if (clock != null) svc._clock = clock;
    return svc;
  }

  static final NotificationService instance =
      NotificationService._(_FlutterLocalNotificationsAdapter());

  static const String alertsChannelId = 'bizmanager_alerts';
  static const String remindersChannelId = 'bizmanager_reminders';
  static const int testNotificationId = 2000000001;

  final NotificationPlatformAdapter _adapter;
  DateTime Function() _clock = DateTime.now;
  bool _initialized = false;
  bool _timeZonesReady = false;
  Future<bool>? _initInFlight;

  bool get isInitialized => _initialized;

  /// Deterministic positive 31-bit notification ID (FNV-1a hash) so the same
  /// reminder always maps to the same Android alarm ID across app restarts.
  static int notificationIdFor(String reminderId) {
    var hash = 0x811c9dc5;
    for (final unit in reminderId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    var id = hash & 0x7FFFFFFF;
    if (id == 0 || id == testNotificationId) id = 1;
    return id;
  }

  /// Maps our repeat frequency string to Android/iOS repeating components.
  static DateTimeComponents? matchComponentsFor(String repeatFrequency) {
    switch (repeatFrequency.toLowerCase()) {
      case 'daily':
        return DateTimeComponents.time;
      case 'weekly':
        return DateTimeComponents.dayOfWeekAndTime;
      case 'monthly':
        return DateTimeComponents.dayOfMonthAndTime;
      case 'yearly':
        return DateTimeComponents.dateAndTime;
      default:
        return null;
    }
  }

  /// Computes the next strictly-future fire timestamp for a reminder while
  /// preserving the original day-of-month / leap-day anchor across steps.
  /// Returns `null` when a one-time reminder is already in the past.
  static DateTime? resolveNextFireTime(
    DateTime dueAt,
    String repeatFrequency, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    if (dueAt.isAfter(ref)) return dueAt;

    final freq = repeatFrequency.toLowerCase();
    if (freq == 'none' || freq.isEmpty) return null;

    for (var step = 1; step <= 5000; step++) {
      final candidate = _addRecurrenceSteps(dueAt, freq, step);
      if (candidate == null) return null;
      if (candidate.isAfter(ref)) return candidate;
    }
    return null;
  }

  static DateTime? _addRecurrenceSteps(
    DateTime anchor,
    String freq,
    int steps,
  ) {
    switch (freq) {
      case 'daily':
        return DateTime(
          anchor.year,
          anchor.month,
          anchor.day + steps,
          anchor.hour,
          anchor.minute,
          anchor.second,
        );
      case 'weekly':
        return DateTime(
          anchor.year,
          anchor.month,
          anchor.day + (7 * steps),
          anchor.hour,
          anchor.minute,
          anchor.second,
        );
      case 'monthly':
        final totalMonths = (anchor.month - 1) + steps;
        final targetYear = anchor.year + (totalMonths ~/ 12);
        final targetMonth = (totalMonths % 12) + 1;
        final lastDay = DateTime(targetYear, targetMonth + 1, 0).day;
        final day = anchor.day > lastDay ? lastDay : anchor.day;
        return DateTime(
          targetYear,
          targetMonth,
          day,
          anchor.hour,
          anchor.minute,
          anchor.second,
        );
      case 'yearly':
        final targetYear = anchor.year + steps;
        final lastDay = DateTime(targetYear, anchor.month + 1, 0).day;
        final day = anchor.day > lastDay ? lastDay : anchor.day;
        return DateTime(
          targetYear,
          anchor.month,
          day,
          anchor.hour,
          anchor.minute,
          anchor.second,
        );
      default:
        return null;
    }
  }

  /// Resolves `tz.local` to an IANA location matching the device's current
  /// timezone name or UTC offset (critical for repeating wall-clock alarms,
  /// since `tz.local` defaults to UTC after `tz.initializeTimeZones()`).
  static tz.Location resolveLocalLocation({DateTime? sample}) {
    final now = sample ?? DateTime.now();
    final db = tz.timeZoneDatabase.locations;
    final name = now.timeZoneName.trim();

    if (db.containsKey(name)) {
      final loc = db[name]!;
      tz.setLocalLocation(loc);
      return loc;
    }

    final targetOffsetMs = now.timeZoneOffset.inMilliseconds;
    tz.Location? preferredMatch;
    tz.Location? fallbackMatch;

    for (final loc in db.values) {
      final localSample = tz.TZDateTime.from(now, loc);
      if (localSample.timeZoneOffset.inMilliseconds != targetOffsetMs) continue;
      final isEtc = loc.name.startsWith('Etc/');
      final matchesAbbr = name.isNotEmpty && localSample.timeZoneName == name;
      if (matchesAbbr && !isEtc) {
        tz.setLocalLocation(loc);
        return loc;
      }
      if (!isEtc && preferredMatch == null) {
        preferredMatch = loc;
      } else {
        fallbackMatch ??= loc;
      }
    }

    final resolved = preferredMatch ?? fallbackMatch ?? tz.UTC;
    tz.setLocalLocation(resolved);
    return resolved;
  }

  void _ensureTimeZonesInitialized() {
    if (_timeZonesReady) return;
    tz.initializeTimeZones();
    resolveLocalLocation(sample: _clock());
    _timeZonesReady = true;
  }

  Future<bool> initialize({bool requestPermissionOnInit = true}) async {
    if (_initialized) return true;
    if (kIsWeb) return false;
    final existing = _initInFlight;
    if (existing != null) return existing;

    final future = _doInitialize(requestPermissionOnInit: requestPermissionOnInit);
    _initInFlight = future;
    try {
      return await future;
    } finally {
      _initInFlight = null;
    }
  }

  Future<bool> _doInitialize({required bool requestPermissionOnInit}) async {
    try {
      _ensureTimeZonesInitialized();
      final ok = await _adapter.initialize();
      await _adapter.createChannels();
      // Mark initialized BEFORE requesting runtime permissions so a transient
      // early-startup permission error never permanently disables scheduling.
      _initialized = ok;
    } catch (e) {
      debugPrint('[BizManager][Notifications] Init failed: ${e.runtimeType}');
      _initialized = false;
      return false;
    }

    if (requestPermissionOnInit && _initialized) {
      try {
        await _adapter.requestNotificationsPermission();
      } catch (e) {
        debugPrint('[BizManager][Notifications] Permission prompt skipped: ${e.runtimeType}');
      }
    }
    return _initialized;
  }

  Future<bool> hasNotificationPermission() async {
    if (!await initialize(requestPermissionOnInit: false)) return false;
    try {
      return await _adapter.areNotificationsEnabled();
    } catch (_) {
      return false;
    }
  }

  Future<bool> hasExactAlarmPermission() async {
    if (!await initialize(requestPermissionOnInit: false)) return false;
    try {
      return await _adapter.canScheduleExactNotifications();
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestNotificationPermission() async {
    if (!await initialize(requestPermissionOnInit: false)) return false;
    try {
      final granted = await _adapter.requestNotificationsPermission();
      if (granted) return true;
      return await _adapter.areNotificationsEnabled();
    } catch (_) {
      return false;
    }
  }

  Future<bool> openNotificationSettings() async {
    if (!await initialize(requestPermissionOnInit: false)) return false;
    try {
      return await _adapter.openAppNotificationSettings();
    } catch (_) {
      return false;
    }
  }

  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!await initialize(requestPermissionOnInit: false)) return;
    try {
      await _adapter.showNow(id: id, title: title, body: body);
    } catch (e) {
      debugPrint('[BizManager][Notifications] showNow failed: ${e.runtimeType}');
    }
  }

  Future<ScheduleResult> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    String repeatFrequency = 'none',
    bool requestPermissionIfNeeded = true,
    bool requestExactAlarmIfNeeded = false,
  }) async {
    final ready = await initialize(requestPermissionOnInit: false);
    if (!ready) {
      return const ScheduleResult(
        status: ScheduleStatus.failed,
        message: 'Local notification service could not initialize on this device.',
      );
    }

    final now = _clock();
    final fireAt = resolveNextFireTime(scheduledAt, repeatFrequency, now: now);
    if (fireAt == null) {
      return const ScheduleResult(
        status: ScheduleStatus.pastDate,
        message: 'Reminder saved, but selected time is in the past so no alarm was scheduled.',
      );
    }

    bool notificationsEnabled;
    try {
      notificationsEnabled = await _adapter.areNotificationsEnabled();
      if (!notificationsEnabled && requestPermissionIfNeeded) {
        await _adapter.requestNotificationsPermission();
        notificationsEnabled = await _adapter.areNotificationsEnabled();
      }
    } catch (e) {
      return ScheduleResult(
        status: ScheduleStatus.failed,
        message: 'Could not verify notification permission (${e.runtimeType}).',
      );
    }

    if (!notificationsEnabled) {
      return const ScheduleResult(
        status: ScheduleStatus.permissionDenied,
        message:
            'Notifications are disabled for BizManager. Enable Notifications in Android App Settings to receive reminders.',
      );
    }

    bool exactAllowed = false;
    try {
      exactAllowed = await _adapter.canScheduleExactNotifications();
      if (!exactAllowed && requestExactAlarmIfNeeded) {
        await _adapter.requestExactAlarmsPermission();
        exactAllowed = await _adapter.canScheduleExactNotifications();
      }
    } catch (_) {
      exactAllowed = false;
    }

    final matchComponents = matchComponentsFor(repeatFrequency);
    // Refresh tz.local in case the user changed timezone since startup.
    resolveLocalLocation(sample: now);
    final tzDate = tz.TZDateTime(
      tz.local,
      fireAt.year,
      fireAt.month,
      fireAt.day,
      fireAt.hour,
      fireAt.minute,
      fireAt.second,
    );

    final primaryMode = exactAllowed
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    try {
      // Clear any previous alarm for this reminder ID before re-scheduling.
      await _adapter.cancel(id);
      await _adapter.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tzDate,
        androidScheduleMode: primaryMode,
        matchDateTimeComponents: matchComponents,
      );
      if (exactAllowed) {
        return ScheduleResult(
          status: ScheduleStatus.scheduledExact,
          scheduledAt: fireAt,
          message: 'Notification scheduled.',
        );
      }
      return ScheduleResult(
        status: ScheduleStatus.scheduledInexact,
        scheduledAt: fireAt,
        message:
            'Reminder scheduled in battery-saving mode (may arrive a few minutes late). Allow "Alarms & reminders" in Settings for exact timing.',
      );
    } on PlatformException catch (e) {
      if (exactAllowed && e.code.toLowerCase().contains('exact')) {
        try {
          await _adapter.zonedSchedule(
            id: id,
            title: title,
            body: body,
            scheduledDate: tzDate,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            matchDateTimeComponents: matchComponents,
          );
          return ScheduleResult(
            status: ScheduleStatus.scheduledInexact,
            scheduledAt: fireAt,
            message:
                'Exact alarm permission is unavailable. Scheduled in inexact mode instead.',
          );
        } catch (fallbackErr) {
          return ScheduleResult(
            status: ScheduleStatus.failed,
            message: 'Failed to schedule notification (${fallbackErr.runtimeType}).',
          );
        }
      }
      return ScheduleResult(
        status: ScheduleStatus.failed,
        message: 'Failed to schedule notification (${e.code}).',
      );
    } catch (e) {
      return ScheduleResult(
        status: ScheduleStatus.failed,
        message: 'Failed to schedule notification (${e.runtimeType}).',
      );
    }
  }

  /// Schedules a diagnostic notification 1 minute ahead using a dedicated ID.
  Future<ScheduleResult> scheduleTestNotification() {
    final target = _clock().add(const Duration(minutes: 1));
    return scheduleReminder(
      id: testNotificationId,
      title: 'BizManager Test Reminder',
      body: 'Scheduled local notifications are working properly on this device.',
      scheduledAt: target,
      requestPermissionIfNeeded: true,
      requestExactAlarmIfNeeded: true,
    );
  }

  Future<void> cancel(int id) async {
    if (!await initialize(requestPermissionOnInit: false)) return;
    try {
      await _adapter.cancel(id);
    } catch (_) {}
  }
}
