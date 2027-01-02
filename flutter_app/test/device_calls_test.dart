import 'dart:async';

import 'package:atomic_habit/api.dart';
import 'package:atomic_habit/coach.dart';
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
  Future<bool> enableCallReminders(bool enabled) async {
    callRemindersEnabled = enabled;
    return true;
  }

  @override
  Future<List<String>> readyCalls(List<Json> tasks, {DateTime? clock}) async =>
      [];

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
  String coachName = 'Atomic Habit';
  String tone = 'friendly';
  @override
  bool get isStaging => false;

  @override
  Future<bool> restoreSession() async => true;

  @override
  Future<void> login(String email, String password) async {}

  @override
  Future<void> logout() async {}

  @override
  Future<Json> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/coach/name') {
      coachName = body!['coach_name'] as String;
      return {'ok': true};
    }
    if (method == 'POST' && path == '/coach/preferences') {
      tone = body!['tone'] as String;
      return {'ok': true};
    }
    return {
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
      'coachProfile': {'coach_name': coachName},
      'coachPreferences': {'tone': tone},
    };
  }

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

  test('legacy coach label becomes Spidey; custom names survive', () {
    expect(TrackerState({}).coachName, 'Spidey');
    expect(
      TrackerState({
        'coachProfile': {'coach_name': 'Atomic Habit'},
      }).coachName,
      'Spidey',
    );
    expect(
      TrackerState({
        'coachProfile': {'coach_name': 'Peter'},
      }).coachName,
      'Peter',
    );
  });

  testWidgets('mobile coach settings rename and reminders route lifecycle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final devices = _FakeDeviceServices(
      locked: false,
      fullScreenAllowed: false,
    );
    final api = _FakeApi();
    await tester.pumpWidget(AtomicHabit(api: api, devices: devices));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.auto_awesome));
    await tester.pumpAndSettle();
    expect(find.text('Spidey'), findsOneWidget);
    await tester.tap(find.byTooltip('Coach settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Rename coach'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Peter');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.coachName, 'Peter');
    expect(find.text('Peter'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Reminders and calls'));
    await tester.pumpAndSettle();
    expect(find.text('Accountability reminders'), findsOneWidget);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Full-screen calls'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Android Special App Access'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Test incoming call screen'));
    // Pop animation, route disposal, call push and lock-status reply each
    // require a frame; do not pumpAndSettle an intentionally animated ring.
    for (
      var i = 0;
      i < 12 && find.byTooltip('Decline').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.byType(AccountabilityCallScreen), findsOneWidget);
    expect(find.byTooltip('Decline'), findsOneWidget);
    await tester.tap(find.byTooltip('Decline'));
    await tester.pumpAndSettle();
    expect(find.text('Peter'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'permission lifecycle obscures workspace without losing chat draft',
    (tester) async {
      final devices = _FakeDeviceServices(
        locked: false,
        fullScreenAllowed: false,
      );
      await tester.pumpWidget(AtomicHabit(api: _FakeApi(), devices: devices));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.auto_awesome));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Draft remains');
      devices.locked = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(
        find.text('Your tasks stay private while your phone is locked.'),
        findsOneWidget,
      );
      expect(find.text('Draft remains'), findsNothing);
      devices.locked = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Draft remains'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'connected call preserves a single coach across lock transitions',
    (tester) async {
      final devices = _FakeDeviceServices(
        locked: false,
        fullScreenAllowed: false,
      );
      final history = <CoachMessage>[];
      await tester.pumpWidget(
        MaterialApp(
          home: AccountabilityCallScreen(
            callKey: 'manual@test',
            outgoing: true,
            data: TrackerState({}),
            api: _FakeApi(),
            devices: devices,
            update: (method, path, [body]) async => true,
            confirm: (title, message) async => false,
            history: history,
          ),
        ),
      );
      await tester.pump();
      final count = history.length;
      expect(count, 1);
      devices.locked = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byType(TypedCoach), findsNothing);
      expect(find.byType(TypedCoach, skipOffstage: false), findsOneWidget);
      devices.locked = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byType(TypedCoach), findsOneWidget);
      expect(history.length, count);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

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
