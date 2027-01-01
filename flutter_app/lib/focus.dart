import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'device_services.dart';
import 'visuals.dart';

class FocusTimerScreen extends StatefulWidget {
  final DeviceServices devices;
  const FocusTimerScreen({super.key, required this.devices});

  @override
  State<FocusTimerScreen> createState() => _FocusTimerScreenState();
}

class _FocusTimerScreenState extends State<FocusTimerScreen>
    with WidgetsBindingObserver {
  static const _endKey = 'atomic_habit_focus_end_time';
  final _android = !kIsWeb && Platform.isAndroid;
  final _native = AndroidDeviceFeatures();
  final _preferences = SharedPreferencesAsync();
  Timer? _ticker;
  DateTime? _end;
  int _minutes = 25;
  int _seconds = 25 * 60;
  bool _running = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restore());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_tick());
  }

  Future<void> _restore() async {
    try {
      final endMillis = _android
          ? await _native.focusEndTime() ?? await _preferences.getInt(_endKey)
          : await _preferences.getInt(_endKey);
      if (endMillis == null || !mounted) return;
      final deadline = DateTime.fromMillisecondsSinceEpoch(endMillis);
      if (deadline.isAfter(DateTime.now())) {
        _end = deadline;
        _running = true;
        _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
        await _tick();
      } else {
        _seconds = 0;
        if (!_android) await _preferences.remove(_endKey);
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _message = 'Timer state unavailable: $e');
    }
  }

  Future<void> _start() async {
    if (_running || _seconds <= 0) return;
    final end = DateTime.now().add(Duration(seconds: _seconds));
    try {
      var notificationsAllowed = true;
      if (_android) {
        notificationsAllowed = await widget.devices
            .requestNotificationsPermission();
        if (notificationsAllowed) await _native.startFocusTimer(_seconds);
      }
      await _preferences.setInt(_endKey, end.millisecondsSinceEpoch);
      if (!_android) {
        await widget.devices.scheduleFocusCompletion(end);
      }
      _end = end;
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
      if (mounted) {
        setState(() {
          _running = true;
          _message = _android
              ? notificationsAllowed
                    ? 'Lock-screen countdown is active. Android battery settings may delay the finish alert.'
                    : 'Timer started. Enable notifications in Android settings to see the countdown on the lock screen.'
              : 'Focus countdown started.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Could not start the timer: $e');
    }
  }

  Future<void> _pause() async {
    final end = _end;
    if (!_running || end == null) return;
    _ticker?.cancel();
    try {
      if (_android) {
        await _native.stopFocusTimer();
      }
      await _preferences.remove(_endKey);
      if (!_android) {
        await widget.devices.cancelFocusCompletion();
      }
      if (mounted) {
        setState(() {
          _seconds = end
              .difference(DateTime.now())
              .inSeconds
              .clamp(0, 60 * 60)
              .toInt();
          _end = null;
          _running = false;
          _message = 'Timer paused.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Could not pause the timer: $e');
    }
  }

  Future<void> _reset() async {
    _ticker?.cancel();
    try {
      if (_android) {
        await _native.stopFocusTimer();
      }
      await _preferences.remove(_endKey);
      if (!_android) {
        await widget.devices.cancelFocusCompletion();
      }
      if (mounted) {
        setState(() {
          _end = null;
          _seconds = _minutes * 60;
          _running = false;
          _message = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Could not reset the timer: $e');
    }
  }

  Future<void> _tick() async {
    final end = _end;
    if (end == null) return;
    final remaining = end.difference(DateTime.now()).inSeconds;
    if (remaining <= 0) {
      _ticker?.cancel();
      _end = null;
      await _preferences.remove(_endKey);
      if (mounted) {
        setState(() {
          _seconds = 0;
          _running = false;
          _message = 'Focus session complete. Take a short break.';
        });
      }
      return;
    }
    if (mounted) setState(() => _seconds = remaining);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _minutes * 60;
    final progress = total == 0
        ? 0.0
        : (_seconds / total).clamp(0.0, 1.0).toDouble();
    return Scaffold(
      appBar: AppBar(title: const Text('Focus timer')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final minutes in [15, 25, 50])
                      ChoiceChip(
                        label: Text('$minutes min'),
                        selected: _minutes == minutes,
                        onSelected: _running
                            ? null
                            : (selected) {
                                if (selected) {
                                  setState(() {
                                    _minutes = minutes;
                                    _seconds = minutes * 60;
                                    _message = null;
                                  });
                                }
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: 240,
                  height: 240,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: progress,
                        strokeWidth: 10,
                        color: crimson,
                        backgroundColor: border,
                      ),
                      Center(
                        child: Text(
                          '${(_seconds ~/ 60).toString().padLeft(2, '0')}:'
                          '${(_seconds % 60).toString().padLeft(2, '0')}',
                          style: const TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: _running ? _pause : _start,
                      icon: Icon(_running ? Icons.pause : Icons.play_arrow),
                      label: Text(_running ? 'Pause' : 'Start focus'),
                    ),
                    OutlinedButton(
                      onPressed: _reset,
                      child: const Text('Reset'),
                    ),
                  ],
                ),
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Text(_message!, textAlign: TextAlign.center),
                  ),
                const SizedBox(height: 18),
                const Text(
                  'On Android, the timer remains visible as a lock-screen '
                  'notification when notifications are allowed. The session '
                  'stays on this device and does not change tracker data.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ice),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
