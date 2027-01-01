import 'dart:async';

import 'package:atomic_habit/api.dart';
import 'package:atomic_habit/device_screens.dart';
import 'package:atomic_habit/device_services.dart';
import 'package:atomic_habit/main.dart';
import 'package:atomic_habit/models.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePreferences implements SharedPreferencesAsync {
  final values = <String, Object>{};

  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;

  @override
  Future<String?> getString(String key) async => values[key] as String?;

  @override
  Future<void> setBool(String key, bool value) async {
    values[key] = value;
  }

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDeviceServices extends DeviceServices {
  _FakeDeviceServices({required this.locked, required this.fullScreenAllowed})
    : super(preferences: _FakePreferences());

  bool locked;
  final bool fullScreenAllowed;
  Completer<bool>? pendingLockCheck;
  int permissionRequests = 0;

  @override
  bool get supportsFullScreenCalls => true;

  @override
  bool get deviceLocked => locked;

  @override
  Future<bool> refreshDeviceLockState() =>
      pendingLockCheck?.future ?? Future.value(locked);

  @override
  Future<bool> canUseFullScreenIntent() async => fullScreenAllowed;

  @override
  Future<bool> requestFullScreenIntentPermission() async {
    permissionRequests++;
    return fullScreenAllowed;
  }

  @override
  Future<void> setFullScreenCallsEnabled(bool enabled) async {
    fullScreenCallsEnabled = enabled;
  }

  @override
  Future<void> syncCallReminders(
    List<Json> tasks, {
    String coachName = 'Atomic Habit',
  }) async {}

  @override
  Future<void> markCallSeen(String key) async {}
}

class _FakeApi implements TrackerApi {
  @override
  bool get isStaging => false;

  @override
  Future<bool> restoreSession() async => true;

  @override
  Future<void> login(String email, String password) async {}

  @override
  Future<void> logout() async {}

  @override
  Future<Json> request(String method, String path, [Json? body]) async => {
    'tasks': [
      {
        'id': 'private-task',
        'title': 'Private task title',
        'status': 'pending',
      },
    ],
    'projects': [],
    'subtasks': [],
    'checkins': [],
    'coachProfile': {'coach_name': 'Spidey'},
  };

  @override
  Future<BinaryResponse> download(
    String method,
    String path, [
    Json? body,
  ]) async => throw UnimplementedError();
}

void main() {
  test('full-screen intent requires opt-in and Android access', () {
    expect(
      shouldUseFullScreenIntent(optedIn: false, permissionGranted: true),
      isFalse,
    );
    expect(
      shouldUseFullScreenIntent(optedIn: true, permissionGranted: false),
      isFalse,
    );
    expect(
      shouldUseFullScreenIntent(optedIn: true, permissionGranted: true),
      isTrue,
    );
  });

  testWidgets('Special App Access opens only after an explicit tap', (
    tester,
  ) async {
    final devices = _FakeDeviceServices(locked: true, fullScreenAllowed: false);
    await tester.pumpWidget(
      MaterialApp(
        home: ReminderSettingsScreen(
          devices: devices,
          sync: () async {},
          testCall: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(devices.permissionRequests, 0);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Full-screen calls'));
    await tester.pumpAndSettle();
    expect(devices.fullScreenCallsEnabled, isTrue);
    expect(devices.permissionRequests, 0);
    expect(find.text('Open Android Special App Access'), findsOneWidget);

    await tester.tap(find.text('Open Android Special App Access'));
    await tester.pumpAndSettle();
    expect(devices.permissionRequests, 1);
    expect(
      find.text(
        'Full-screen access is off. Reminders remain private notifications.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('locked workspace and call screen hide task details', (
    tester,
  ) async {
    final devices = _FakeDeviceServices(locked: true, fullScreenAllowed: false);
    await tester.pumpWidget(AtomicHabit(api: _FakeApi(), devices: devices));
    await tester.pumpAndSettle();
    expect(find.text('Private task title'), findsNothing);
    expect(
      find.text('Your tasks stay private while your phone is locked.'),
      findsOneWidget,
    );

    final callDevices = _FakeDeviceServices(
      locked: false,
      fullScreenAllowed: false,
    )..pendingLockCheck = Completer<bool>();
    final data = TrackerState({
      'tasks': [
        {
          'id': 'private-task',
          'title': 'Private task title',
          'status': 'pending',
        },
      ],
      'coachProfile': {'coach_name': 'Spidey'},
    });
    await tester.pumpWidget(
      MaterialApp(
        home: AccountabilityCallScreen(
          callKey: 'private-task@2027-01-01T10:00',
          data: data,
          api: CloudflareApi(baseUri: Uri.parse(CloudflareApi.stagingOrigin)),
          devices: callDevices,
          update: (method, path, [body]) async => true,
          confirm: (title, message) async => true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Private task title'), findsNothing);
    expect(find.text('Answer'), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);

    callDevices.pendingLockCheck!.complete(true);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Answer'));
    await tester.pump();
    expect(find.text('Private task title'), findsNothing);
    expect(find.text('Call connected'), findsOneWidget);
    expect(
      find.text('Unlock your phone to continue this private check-in.'),
      findsOneWidget,
    );
  });
}
