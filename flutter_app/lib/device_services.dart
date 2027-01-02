import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'api.dart';
import 'callback_logic.dart';

export 'callback_logic.dart'
    show callReminderPlan, dueCallKeys, isStandaloneCall;

const focusPlatform = MethodChannel('atomic_habit/focus');
const detoxPlatform = MethodChannel('atomic_habit/detox');
const callsPlatform = MethodChannel('atomic_habit/calls');

class DeviceServices {
  static const _enabledKey = 'atomic_habit_call_reminders_enabled';
  static const _fullScreenEnabledKey = 'atomic_habit_full_screen_calls_enabled';
  static const _scheduledKey = 'atomic_habit_call_reminders_scheduled';
  static const _scheduledFullScreenKey =
      'atomic_habit_call_reminders_full_screen';
  static const _receiptsKey = 'atomic_habit_call_reminders_receipts';
  static const _snoozesKey = 'spidey_call_snooze_until';
  static const _scheduleVersionKey = 'spidey_call_schedule_version';
  Future<void> _reminderWork = Future.value();
  final FlutterLocalNotificationsPlugin _notifications;
  final SharedPreferencesAsync _preferences;
  Future<void>? _initializing;
  String? initializationError;
  bool callRemindersEnabled = false;
  bool fullScreenCallsEnabled = false;
  bool? _deviceLocked;
  int _lockRevision = 0;
  void Function(String callKey, String? action)? _onIncomingCall;
  ({String key, String? action})? _pendingCall;
  bool get supportsFullScreenCalls => !kIsWeb && Platform.isAndroid;
  bool get deviceLocked => supportsFullScreenCalls && _deviceLocked != false;

  set onIncomingCall(void Function(String callKey, String? action)? callback) {
    _onIncomingCall = callback;
    final pending = _pendingCall;
    if (callback != null && pending != null) {
      _pendingCall = null;
      callback(pending.key, pending.action);
    }
  }

  DeviceServices({
    FlutterLocalNotificationsPlugin? notifications,
    SharedPreferencesAsync? preferences,
  }) : _notifications = notifications ?? FlutterLocalNotificationsPlugin(),
       _preferences = preferences ?? SharedPreferencesAsync();

  Future<void> initialize() {
    return _initializing ??= _initialize();
  }

  Future<void> _initialize() async {
    tz_data.initializeTimeZones();
    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
    callRemindersEnabled = await _preferences.getBool(_enabledKey) ?? false;
    fullScreenCallsEnabled =
        await _preferences.getBool(_fullScreenEnabledKey) ?? false;
    final windows = WindowsInitializationSettings(
      appName: 'Spidey Tracker',
      appUserModelId: 'AtomicHabit.Tracker.Preview',
      guid: '{9fcd0032-2db1-44a4-87c5-f1e6d19fd1a2}',
      groupName: 'atomic-habit-reminders',
    );
    final initialized = await _notifications.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_stat_notification'),
        windows: windows,
      ),
      onDidReceiveNotificationResponse: _handleResponse,
    );
    if (initialized == false) {
      throw StateError('Local notifications could not be initialized.');
    }
    final launch = await _notifications.getNotificationAppLaunchDetails();
    final response = launch?.notificationResponse;
    if (launch?.didNotificationLaunchApp == true && response != null) {
      _handleResponse(response);
    }
    await refreshDeviceLockState();
  }

  Future<bool> enableCallReminders(bool enabled) async {
    await initialize();
    if (enabled && !await requestNotificationsPermission()) return false;
    callRemindersEnabled = enabled;
    await _preferences.setBool(_enabledKey, enabled);
    return true;
  }

  Future<bool> requestNotificationsPermission() async {
    await initialize();
    if (kIsWeb || !Platform.isAndroid) return true;
    final allowed = await _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    return allowed == true;
  }

  Future<void> setFullScreenCallsEnabled(bool enabled) async {
    await initialize();
    if (enabled && !supportsFullScreenCalls) {
      throw UnsupportedError(
        'Full-screen calls are only available on Android.',
      );
    }
    fullScreenCallsEnabled = enabled;
    await _preferences.setBool(_fullScreenEnabledKey, enabled);
  }

  Future<bool> canUseFullScreenIntent() async {
    await initialize();
    if (!supportsFullScreenCalls) return false;
    return AndroidDeviceFeatures().canUseFullScreenIntent();
  }

  Future<bool> requestFullScreenIntentPermission() async {
    await initialize();
    if (!supportsFullScreenCalls) return false;
    final androidNotifications = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidNotifications == null) {
      throw StateError('Android notification permissions are unavailable.');
    }
    final granted = await androidNotifications
        .requestFullScreenIntentPermission();
    if (granted != null) return granted;
    return canUseFullScreenIntent();
  }

  Future<bool> refreshDeviceLockState() async {
    if (!supportsFullScreenCalls) {
      _deviceLocked = false;
      return false;
    }
    final revision = _lockRevision;
    _deviceLocked = null;
    final locked = await AndroidDeviceFeatures().isDeviceLocked();
    if (revision == _lockRevision) _deviceLocked = locked;
    return deviceLocked;
  }

  void obscureDeviceLockState() {
    if (supportsFullScreenCalls) {
      _lockRevision++;
      _deviceLocked = null;
    }
  }

  Future<void> scheduleFocusCompletion(DateTime end) async {
    await initialize();
    await _notifications.zonedSchedule(
      id: 7001,
      title: 'Focus session finished',
      body: 'Take a short break, then update your tracker.',
      scheduledDate: tz.TZDateTime.from(end, tz.local),
      notificationDetails: const NotificationDetails(
        windows: WindowsNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: 'focus',
    );
  }

  Future<void> cancelFocusCompletion() async {
    await initialize();
    await _notifications.cancel(id: 7001);
  }

  // Serialize alarm reconciliation, snoozes and receipts to avoid an automatic
  // sync replacing a just-created callback or reviving a completed call.
  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _reminderWork.then((_) => work());
    _reminderWork = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<bool> _fullScreenIntentEnabled() async {
    if (!supportsFullScreenCalls ||
        !callRemindersEnabled ||
        !fullScreenCallsEnabled) {
      return false;
    }
    return shouldUseFullScreenIntent(
      optedIn: fullScreenCallsEnabled,
      permissionGranted: await canUseFullScreenIntent(),
    );
  }

  Future<void> _scheduleCall(
    String key,
    DateTime at,
    String coachName, {
    required bool fullScreenIntent,
  }) async {
    final now = DateTime.now();
    await _notifications.zonedSchedule(
      id: stableNotificationId(key),
      title: '$coachName is calling',
      body: 'Answer for a private check-in, or call back later.',
      scheduledDate: tz.TZDateTime.from(
        at.isAfter(now) ? at : now.add(const Duration(seconds: 2)),
        tz.local,
      ),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'atomic_habit_accountability',
          'Accountability reminders',
          channelDescription:
              'Optional reminders for open tasks past their due time.',
          importance: Importance.high,
          priority: Priority.high,
          category: fullScreenIntent
              ? AndroidNotificationCategory.call
              : AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.private,
          icon: 'ic_stat_notification',
          fullScreenIntent: fullScreenIntent,
          actions: [
            AndroidNotificationAction(
              'answer',
              'Answer',
              showsUserInterface: true,
            ),
            AndroidNotificationAction(
              'snooze1',
              'In 1 hour',
              showsUserInterface: true,
            ),
            AndroidNotificationAction(
              'snooze2',
              'In 2 hours',
              showsUserInterface: true,
            ),
          ],
        ),
        windows: WindowsNotificationDetails(),
      ),
      // User-visible reminder, not an emergency or phone alarm. The OS may delay it.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: 'call:${Uri.encodeComponent(key)}',
    );
  }

  Future<void> syncCallReminders(
    List<Json> tasks, {
    String coachName = 'Spidey',
  }) => _serial(() async {
    await initialize();
    final previous = await _readStringMap(_scheduledKey);
    final receipts = await _readIntMap(_receiptsKey);
    final snoozes = await _readIntMap(_snoozesKey);
    final fullScreenIntent = await _fullScreenIntentEnabled();
    final fullScreenModeChanged =
        await _preferences.getBool(_scheduledFullScreenKey) != fullScreenIntent;
    final now = DateTime.now();
    final candidates = callReminderPlan(
      tasks,
      receipts.keys.toSet(),
      snoozes,
      now,
    );
    final rows = callRemindersEnabled
        ? candidates.take(64).toList()
        : <({String key, DateTime at})>[];
    final next = <String, int>{};
    final migrate = (await _preferences.getInt(_scheduleVersionKey) ?? 0) != 2;
    for (final item in rows) {
      final id = stableNotificationId(item.key);
      next[item.key] = id;
      if (!migrate && previous[item.key] == id && !fullScreenModeChanged) {
        continue;
      }
      await _scheduleCall(
        item.key,
        item.at,
        coachName,
        fullScreenIntent: fullScreenIntent,
      );
    }
    for (final entry in previous.entries) {
      if (!next.containsKey(entry.key)) {
        await _notifications.cancel(id: entry.value);
      }
    }
    // Remove snoozes for completed/deleted/rescheduled tasks or disabled reminders.
    final validKeys = candidates.map((item) => item.key).toSet();
    snoozes.removeWhere(
      (key, _) => !callRemindersEnabled || !validKeys.contains(key),
    );
    await _preferences.setString(_snoozesKey, jsonEncode(snoozes));
    await _preferences.setString(_scheduledKey, jsonEncode(next));
    await _preferences.setBool(_scheduledFullScreenKey, fullScreenIntent);
    await _preferences.setInt(_scheduleVersionKey, 2);
  });

  Future<List<String>> readyCalls(List<Json> tasks, {DateTime? clock}) =>
      _serial(() async {
        await initialize();
        if (!callRemindersEnabled) return <String>[];
        final receipts = await _readIntMap(_receiptsKey);
        final snoozes = await _readIntMap(_snoozesKey);
        return dueCallKeys(
          tasks,
          receipts.keys.toSet(),
          clock ?? DateTime.now(),
          snoozes: snoozes,
        );
      });

  Future<String?> foregroundDueCall(List<Json> tasks, {DateTime? clock}) async {
    final ready = await readyCalls(tasks, clock: clock);
    return ready.isEmpty ? null : ready.first;
  }

  /// Persist the new callback separately from the task deadline. No server write.
  Future<DateTime> snoozeCall(
    String key,
    Duration delay, {
    String coachName = 'Spidey',
  }) => _serial(() async {
    await initialize();
    if (!callRemindersEnabled) throw StateError('Enable call reminders first.');
    if (delay < const Duration(minutes: 1) ||
        delay > const Duration(hours: 24)) {
      throw ArgumentError('Choose a callback between 1 minute and 24 hours.');
    }
    final at = DateTime.now().add(delay);
    final snoozes = await _readIntMap(_snoozesKey);
    final schedule = await _readIntMap(_scheduledKey);
    final receipts = await _readIntMap(_receiptsKey);
    // Schedule under the same notification ID: the old alarm is replaced, not duplicated.
    await _scheduleCall(
      key,
      at,
      coachName,
      fullScreenIntent: await _fullScreenIntentEnabled(),
    );
    snoozes[key] = at.millisecondsSinceEpoch;
    schedule[key] = stableNotificationId(key);
    receipts.remove(key);
    await _preferences.setString(_snoozesKey, jsonEncode(snoozes));
    await _preferences.setString(_scheduledKey, jsonEncode(schedule));
    await _preferences.setString(_receiptsKey, jsonEncode(receipts));
    return at;
  });

  Future<void> markCallSeen(String key) => _serial(() async {
    final receipts = await _readIntMap(_receiptsKey);
    receipts[key] = DateTime.now().millisecondsSinceEpoch;
    final cutoff = DateTime.now()
        .subtract(const Duration(days: 32))
        .millisecondsSinceEpoch;
    receipts.removeWhere((_, timestamp) => timestamp < cutoff);
    await _preferences.setString(_receiptsKey, jsonEncode(receipts));
    final snoozes = await _readIntMap(_snoozesKey);
    snoozes.remove(key);
    await _preferences.setString(_snoozesKey, jsonEncode(snoozes));
    final scheduled = await _readStringMap(_scheduledKey);
    final id = scheduled.remove(key);
    if (id != null) await _notifications.cancel(id: id);
    await _preferences.setString(_scheduledKey, jsonEncode(scheduled));
  });

  Future<void> cancelCallReminders() => _serial(() async {
    await initialize();
    final scheduled = await _readIntMap(_scheduledKey);
    for (final id in scheduled.values) {
      await _notifications.cancel(id: id);
    }
    await _preferences.setString(_scheduledKey, '{}');
    await _preferences.setString(_snoozesKey, '{}');
    await _preferences.setString(_receiptsKey, '{}');
  });

  void _handleResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || !payload.startsWith('call:')) return;
    final key = Uri.decodeComponent(payload.substring(5));
    if (key.split('@').first.isEmpty) return;
    final action = response.actionId;
    final callback = _onIncomingCall;
    if (callback == null) {
      _pendingCall = (key: key, action: action);
    } else {
      callback(key, action);
    }
  }

  Future<Map<String, int>> _readIntMap(String key) async {
    final value = await _preferences.getString(key);
    if (value == null) return {};
    final decoded = jsonDecode(value);
    if (decoded is! Map) return {};
    return decoded.map(
      (key, value) => MapEntry(key.toString(), (value as num).toInt()),
    );
  }

  Future<Map<String, int>> _readStringMap(String key) => _readIntMap(key);
}

int stableNotificationId(String value) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(value)) {
    hash = ((hash ^ byte) * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

bool shouldUseFullScreenIntent({
  required bool optedIn,
  required bool permissionGranted,
}) => optedIn && permissionGranted;

class DetoxApp {
  final String packageName;
  final String label;
  const DetoxApp(this.packageName, this.label);

  factory DetoxApp.fromMap(Map<Object?, Object?> value) =>
      DetoxApp(value['packageName'] as String, value['label'] as String);
}

class AndroidDeviceFeatures {
  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Future<int?> focusEndTime() async {
    if (!_isAndroid) return null;
    return focusPlatform.invokeMethod<int>('endTime');
  }

  Future<void> startFocusTimer(int seconds) async {
    if (_isAndroid) {
      await focusPlatform.invokeMethod<void>('start', {'seconds': seconds});
    }
  }

  Future<void> stopFocusTimer() async {
    if (_isAndroid) await focusPlatform.invokeMethod<void>('stop');
  }

  Future<bool> isDetoxAccessibilityEnabled() async {
    if (!_isAndroid) return false;
    return await detoxPlatform.invokeMethod<bool>('isAccessibilityEnabled') ??
        false;
  }

  Future<void> openAccessibilitySettings() async {
    if (_isAndroid) {
      await detoxPlatform.invokeMethod<void>('openAccessibilitySettings');
    }
  }

  Future<List<DetoxApp>> listLaunchableApps() async {
    if (!_isAndroid) return const [];
    final rows =
        await detoxPlatform.invokeListMethod<Map<Object?, Object?>>(
          'listApps',
        ) ??
        const [];
    return rows.map(DetoxApp.fromMap).toList();
  }

  Future<void> startDetox({
    required List<String> blockedPackages,
    required int durationMinutes,
  }) async {
    if (_isAndroid) {
      await detoxPlatform.invokeMethod<void>('start', {
        'blockedPackages': blockedPackages,
        'durationMinutes': durationMinutes,
      });
    }
  }

  Future<void> stopDetox() async {
    if (_isAndroid) await detoxPlatform.invokeMethod<void>('stop');
  }

  Future<void> pauseDetox() async {
    if (_isAndroid) await detoxPlatform.invokeMethod<void>('pause');
  }

  Future<bool> canUseFullScreenIntent() async {
    if (!_isAndroid) return false;
    final allowed = await callsPlatform.invokeMethod<bool>(
      'canUseFullScreenIntent',
    );
    if (allowed == null) {
      throw StateError('Android full-screen intent status is unavailable.');
    }
    return allowed;
  }

  Future<bool> isDeviceLocked() async {
    if (!_isAndroid) return false;
    final locked = await callsPlatform.invokeMethod<bool>('isDeviceLocked');
    if (locked == null) {
      throw StateError('Android lock-screen status is unavailable.');
    }
    return locked;
  }

  Future<void> saveDetoxSchedule({
    required bool enabled,
    required int startMinute,
    required int endMinute,
    required List<String> blockedPackages,
  }) async {
    if (!_isAndroid) return;
    await detoxPlatform.invokeMethod<void>('saveSchedule', {
      'enabled': enabled,
      'startMinute': startMinute,
      'endMinute': endMinute,
      'blockedPackages': blockedPackages,
    });
  }

  Future<Map<String, dynamic>> detoxStatus() async {
    if (!_isAndroid) return const {};
    return await detoxPlatform.invokeMapMethod<String, dynamic>('status') ??
        const {};
  }
}
