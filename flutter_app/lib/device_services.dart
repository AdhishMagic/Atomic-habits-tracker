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
import 'models.dart';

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
  final FlutterLocalNotificationsPlugin _notifications;
  final SharedPreferencesAsync _preferences;
  Future<void>? _initializing;
  String? initializationError;
  bool callRemindersEnabled = false;
  bool fullScreenCallsEnabled = false;
  bool? _deviceLocked;
  void Function(String callKey)? _onIncomingCall;
  String? _pendingCallKey;

  bool get supportsFullScreenCalls => !kIsWeb && Platform.isAndroid;
  bool get deviceLocked => supportsFullScreenCalls && _deviceLocked != false;

  set onIncomingCall(void Function(String callKey)? callback) {
    _onIncomingCall = callback;
    final pending = _pendingCallKey;
    if (callback != null && pending != null) {
      _pendingCallKey = null;
      callback(pending);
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
    final payload = launch?.notificationResponse?.payload;
    if (launch?.didNotificationLaunchApp == true && payload != null) {
      _handlePayload(payload);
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
    _deviceLocked = null;
    final locked = await AndroidDeviceFeatures().isDeviceLocked();
    _deviceLocked = locked;
    return locked;
  }

  void obscureDeviceLockState() {
    if (supportsFullScreenCalls) _deviceLocked = null;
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

  Future<void> syncCallReminders(
    List<Json> tasks, {
    String coachName = 'Atomic Habit',
  }) async {
    await initialize();
    final previous = await _readStringMap(_scheduledKey);
    final receipts = await _readIntMap(_receiptsKey);
    var fullScreenIntent = false;
    if (supportsFullScreenCalls &&
        callRemindersEnabled &&
        fullScreenCallsEnabled) {
      fullScreenIntent = shouldUseFullScreenIntent(
        optedIn: fullScreenCallsEnabled,
        permissionGranted: await canUseFullScreenIntent(),
      );
    }
    final fullScreenModeChanged =
        await _preferences.getBool(_scheduledFullScreenKey) != fullScreenIntent;
    final now = DateTime.now();
    final candidates = <({String key, DateTime at})>[];
    if (callRemindersEnabled) {
      for (final task in tasks) {
        final due = text(task, 'due_at');
        if (task['deleted_at'] != null ||
            text(task, 'status') == 'done' ||
            due.length != 16) {
          continue;
        }
        final parsed = DateTime.tryParse('$due:00+05:30');
        if (parsed == null) continue;
        final at = parsed.add(const Duration(minutes: 5));
        if (at.isBefore(now.subtract(const Duration(hours: 24))) ||
            at.isAfter(now.add(const Duration(days: 30)))) {
          continue;
        }
        final key = '${text(task, 'id')}@$due';
        if (receipts.containsKey(key)) continue;
        candidates.add((key: key, at: at));
      }
    }
    candidates.sort((a, b) => a.at.compareTo(b.at));
    final rows = candidates.take(64).toList();
    final next = <String, int>{};
    for (final item in rows) {
      final id = stableNotificationId(item.key);
      next[item.key] = id;
      if (previous[item.key] == id && !fullScreenModeChanged) continue;
      await _notifications.zonedSchedule(
        id: id,
        title: '$coachName is calling',
        body: 'Time for a private accountability check-in.',
        scheduledDate: tz.TZDateTime.from(
          item.at.isBefore(now) ? now.add(const Duration(seconds: 2)) : item.at,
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
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'call:${Uri.encodeComponent(item.key)}',
      );
    }
    for (final entry in previous.entries) {
      if (!next.containsKey(entry.key)) {
        await _notifications.cancel(id: entry.value);
      }
    }
    await _preferences.setString(_scheduledKey, jsonEncode(next));
    await _preferences.setBool(_scheduledFullScreenKey, fullScreenIntent);
  }

  Future<void> markCallSeen(String key) async {
    final receipts = await _readIntMap(_receiptsKey);
    receipts[key] = DateTime.now().millisecondsSinceEpoch;
    final cutoff = DateTime.now()
        .subtract(const Duration(days: 32))
        .millisecondsSinceEpoch;
    receipts.removeWhere((_, timestamp) => timestamp < cutoff);
    await _preferences.setString(_receiptsKey, jsonEncode(receipts));
    final scheduled = await _readStringMap(_scheduledKey);
    final id = scheduled.remove(key);
    if (id != null) await _notifications.cancel(id: id);
    await _preferences.setString(_scheduledKey, jsonEncode(scheduled));
  }

  void _handleResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload != null) _handlePayload(payload);
  }

  void _handlePayload(String payload) {
    if (!payload.startsWith('call:')) return;
    final key = Uri.decodeComponent(payload.substring(5));
    final taskId = key.split('@').first;
    if (taskId.isEmpty) return;
    final callback = _onIncomingCall;
    if (callback == null) {
      _pendingCallKey = key;
    } else {
      callback(key);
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
