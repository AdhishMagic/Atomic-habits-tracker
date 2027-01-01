import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'api.dart';
import 'coach.dart';
import 'device_services.dart';
import 'models.dart';
import 'visuals.dart';

class ReminderSettingsScreen extends StatefulWidget {
  final DeviceServices devices;
  final Future<void> Function() sync;
  final VoidCallback testCall;
  const ReminderSettingsScreen({
    super.key,
    required this.devices,
    required this.sync,
    required this.testCall,
  });

  @override
  State<ReminderSettingsScreen> createState() => _ReminderSettingsScreenState();
}

class _ReminderSettingsScreenState extends State<ReminderSettingsScreen>
    with WidgetsBindingObserver {
  bool _enabled = false;
  bool _fullScreenCalls = false;
  bool? _fullScreenAvailable;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _enabled = widget.devices.callRemindersEnabled;
    _fullScreenCalls = widget.devices.fullScreenCallsEnabled;
    if (widget.devices.supportsFullScreenCalls) {
      unawaited(_refreshFullScreenAvailability());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        widget.devices.supportsFullScreenCalls) {
      unawaited(_refreshFullScreenAvailability());
    }
  }

  Future<void> _toggle(bool enabled) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await widget.devices.enableCallReminders(enabled);
      if (!saved) {
        setState(
          () => _error =
              'Notifications were not allowed. Enable them in Android settings to receive calls.',
        );
        return;
      }
      setState(() => _enabled = enabled);
      await widget.sync();
    } catch (e) {
      if (mounted) setState(() => _error = 'Reminder setup failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleFullScreenCalls(bool enabled) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.devices.setFullScreenCallsEnabled(enabled);
      if (!mounted) return;
      setState(() => _fullScreenCalls = enabled);
      await widget.sync();
    } catch (e) {
      if (mounted) setState(() => _error = 'Full-screen call setup failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshFullScreenAvailability() async {
    try {
      final allowed = await widget.devices.canUseFullScreenIntent();
      if (mounted) setState(() => _fullScreenAvailable = allowed);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = 'Android full-screen access could not be checked: $e',
        );
      }
    }
  }

  Future<void> _requestFullScreenAccess() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final allowed = await widget.devices.requestFullScreenIntentPermission();
      if (!mounted) return;
      setState(() => _fullScreenAvailable = allowed);
      await widget.sync();
      if (!allowed && mounted) {
        setState(
          () => _error =
              'Full-screen access is off. Reminders remain private notifications.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Full-screen access setup failed: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Reminders and calls')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Accountability reminders',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'When enabled, this device schedules a private reminder five '
                  'minutes after an open task is due. It opens an incoming-call '
                  'screen with a voice conversation. Reminders use only task '
                  'due times already in your Cloudflare workspace and are '
                  'scheduled locally on this device.',
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _enabled,
                  onChanged: _busy ? null : _toggle,
                  title: const Text('Enable due-time reminders'),
                ),
                if (widget.devices.supportsFullScreenCalls) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _fullScreenCalls,
                    onChanged: _busy ? null : _toggleFullScreenCalls,
                    title: const Text('Full-screen calls'),
                    subtitle: const Text(
                      'Optional Android mode. Task details and voice coaching '
                      'stay hidden until your phone is unlocked.',
                    ),
                  ),
                  if (_fullScreenCalls && _fullScreenAvailable == false)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _requestFullScreenAccess,
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Open Android Special App Access'),
                    ),
                  if (_fullScreenCalls && _fullScreenAvailable == true)
                    const Text(
                      'Android full-screen access is allowed.',
                      style: TextStyle(color: ice, fontSize: 12),
                    ),
                  if (_fullScreenCalls && _fullScreenAvailable == null)
                    TextButton(
                      onPressed: _busy ? null : _refreshFullScreenAvailability,
                      child: const Text('Check Android full-screen access'),
                    ),
                ],
                OutlinedButton.icon(
                  onPressed: _busy ? null : widget.testCall,
                  icon: const Icon(Icons.call),
                  label: const Text('Test incoming call screen'),
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Android may delay scheduled alerts due to battery settings '
                  'or manufacturer background limits. Windows scheduled '
                  'notifications require the app to be installed in a way that '
                  'supports Windows toast notifications.',
                  style: TextStyle(color: ice, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class AccountabilityCallScreen extends StatefulWidget {
  final String callKey;
  final TrackerState data;
  final TrackerApi api;
  final DeviceServices devices;
  final Future<bool> Function(String, String, [Json?]) update;
  final Future<bool> Function(String, String) confirm;
  const AccountabilityCallScreen({
    super.key,
    required this.callKey,
    required this.data,
    required this.api,
    required this.devices,
    required this.update,
    required this.confirm,
  });

  @override
  State<AccountabilityCallScreen> createState() =>
      _AccountabilityCallScreenState();
}

class _AccountabilityCallScreenState extends State<AccountabilityCallScreen>
    with WidgetsBindingObserver {
  Timer? _clock;
  DateTime? _started;
  bool _answered = false;
  bool _deviceLocked = true;
  bool _allowPop = false;
  int _elapsed = 0;
  String? _error;
  String get _taskId => widget.callKey.split('@').first;
  String get _coachName =>
      text(widget.data.coachProfile, 'coach_name', 'Atomic Habit');
  Json? get _task {
    for (final task in widget.data.tasks) {
      if (task['id'] == _taskId) return task;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _deviceLocked = widget.devices.supportsFullScreenCalls;
    unawaited(_refreshDeviceLockState());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused) &&
        widget.devices.supportsFullScreenCalls) {
      widget.devices.obscureDeviceLockState();
      if (mounted) setState(() => _deviceLocked = true);
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_refreshDeviceLockState());
    }
  }

  Future<void> _refreshDeviceLockState() async {
    try {
      final locked = await widget.devices.refreshDeviceLockState();
      if (!mounted) return;
      setState(() {
        _deviceLocked = locked;
        _error = null;
      });
      if (!locked && _answered) _startClock();
    } catch (_) {
      if (mounted) {
        setState(() {
          _deviceLocked = true;
          _error = 'Unlock could not be verified. Private details stay hidden.';
        });
      }
    }
  }

  void _startClock() {
    _started ??= DateTime.now();
    _clock ??= Timer.periodic(const Duration(seconds: 1), (_) {
      final started = _started;
      if (started != null && mounted) {
        setState(() => _elapsed = DateTime.now().difference(started).inSeconds);
      }
    });
  }

  Future<void> _answer() async {
    setState(() => _answered = true);
    if (!_deviceLocked) _startClock();
  }

  Future<void> _close() async {
    _clock?.cancel();
    try {
      await widget.devices.markCallSeen(widget.callKey);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Call receipt could not be saved: $e');
        return;
      }
    }
    if (mounted) {
      setState(() => _allowPop = true);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = _coachName;
    final taskTitle = _deviceLocked || _task == null
        ? null
        : text(_task!, 'title');
    final time =
        '${(_elapsed ~/ 60).toString().padLeft(2, '0')}:'
        '${(_elapsed % 60).toString().padLeft(2, '0')}';
    return PopScope(
      canPop: !_deviceLocked || _allowPop,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _answered ? 'Accountability call · $time' : 'Incoming call',
          ),
          automaticallyImplyLeading: false,
          actions: [
            if (_answered && !_deviceLocked)
              IconButton(
                tooltip: 'End call',
                onPressed: _close,
                icon: const Icon(Icons.call_end),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: _deviceLocked
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(
                          radius: 54,
                          backgroundColor: crimson,
                          child: Icon(
                            _answered ? Icons.lock_outline : Icons.call,
                            size: 44,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          _answered ? 'Call connected' : '$name is calling',
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _answered
                              ? 'Unlock your phone to continue this private check-in.'
                              : 'Task details stay hidden until your phone is unlocked.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 28),
                        if (_answered)
                          OutlinedButton.icon(
                            onPressed: _close,
                            icon: const Icon(Icons.call_end),
                            label: const Text('End call'),
                          )
                        else
                          Wrap(
                            spacing: 16,
                            children: [
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.green,
                                ),
                                onPressed: _answer,
                                icon: const Icon(Icons.call),
                                label: const Text('Answer'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _close,
                                icon: const Icon(Icons.call_end),
                                label: const Text('Decline'),
                              ),
                            ],
                          ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Text(
                              _error!,
                              style: const TextStyle(color: Colors.redAccent),
                            ),
                          ),
                      ],
                    ),
                  )
                : _answered
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            taskTitle == null
                                ? '$name is here for a private check-in.'
                                : '$name is checking in about “$taskTitle”. '
                                      'Nothing will be changed without your confirmation.',
                          ),
                        ),
                      ),
                      TypedCoach(
                        data: widget.data,
                        busy: false,
                        update: widget.update,
                        confirm: widget.confirm,
                        request: widget.api.request,
                        initialVoice: true,
                      ),
                      if (_error != null)
                        Text(
                          _error!,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                    ],
                  )
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(
                          radius: 54,
                          backgroundColor: crimson,
                          child: const Icon(Icons.call, size: 44),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          '$name is calling',
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (taskTitle != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text('Task check-in · $taskTitle'),
                          ),
                        const SizedBox(height: 28),
                        Wrap(
                          spacing: 16,
                          children: [
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.green,
                              ),
                              onPressed: _answer,
                              icon: const Icon(Icons.call),
                              label: const Text('Answer'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _close,
                              icon: const Icon(Icons.call_end),
                              label: const Text('Decline'),
                            ),
                          ],
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Text(
                              _error!,
                              style: const TextStyle(color: Colors.redAccent),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
