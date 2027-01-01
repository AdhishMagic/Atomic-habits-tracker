import 'dart:io';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'device_services.dart';

class DetoxScreen extends StatefulWidget {
  const DetoxScreen({super.key});

  @override
  State<DetoxScreen> createState() => _DetoxScreenState();
}

class _DetoxScreenState extends State<DetoxScreen> with WidgetsBindingObserver {
  final _device = AndroidDeviceFeatures();
  List<DetoxApp> _apps = [];
  Set<String> _blocked = {};
  Map<String, dynamic> _status = {};
  TimeOfDay _start = const TimeOfDay(hour: 19, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 21, minute: 0);
  bool _busy = false;
  String? _error;
  bool get _android => !kIsWeb && Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    if (!_android || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final values = await Future.wait([
        _device.listLaunchableApps(),
        _device.detoxStatus(),
      ]);
      final apps = values[0] as List<DetoxApp>;
      final status = values[1] as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _status = status;
        _blocked = Set<String>.from(
          (status['blockedPackages'] as List? ?? []).cast<String>(),
        );
        _start = _timeFromMinute(status['startMinute'], _start);
        _end = _timeFromMinute(status['endMinute'], _end);
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load Android detox: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  TimeOfDay _timeFromMinute(Object? value, TimeOfDay fallback) {
    final minutes = value is num
        ? value.toInt()
        : fallback.hour * 60 + fallback.minute;
    if (minutes < 0 || minutes >= 1440) return fallback;
    return TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
  }

  Future<void> _requestAccessibility() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Optional Android accessibility access'),
        content: const Text(
          'During an active session, Android reports which app is in the '
          'foreground so Spidey Tracker can return only the apps you selected '
          'to Home. The service does not read screen contents or keystrokes, '
          'keep app-usage history, or send app activity anywhere. You can turn '
          'the service off in Android settings at any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Review Android setting'),
          ),
        ],
      ),
    );
    if (accepted == true) {
      await _device.openAccessibilitySettings();
      if (mounted) {
        setState(
          () => _error =
              'Enable Spidey Tracker Detox in Accessibility settings, then return here.',
        );
      }
    }
  }

  Future<void> _pickTime(bool start) async {
    final value = start ? _start : _end;
    final picked = await showTimePicker(context: context, initialTime: value);
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
    });
  }

  Future<void> _saveSchedule(bool enabled) async {
    if (_busy) return;
    if (enabled && (_start.hour == _end.hour && _start.minute == _end.minute)) {
      setState(() => _error = 'Choose different start and end times.');
      return;
    }
    if (enabled && _blocked.isEmpty) {
      setState(
        () => _error = 'Select at least one app for the daily schedule.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _device.saveDetoxSchedule(
        enabled: enabled,
        startMinute: _start.hour * 60 + _start.minute,
        endMinute: _end.hour * 60 + _end.minute,
        blockedPackages: _blocked.toList(),
      );
      await _loadAfterOperation();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save schedule: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startSession() async {
    if (_busy) return;
    if (_blocked.isEmpty) {
      setState(() => _error = 'Select at least one app to block first.');
      return;
    }
    final accessibilityEnabled = await _device.isDetoxAccessibilityEnabled();
    if (!mounted) return;
    if (!accessibilityEnabled) {
      await _requestAccessibility();
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start a 25-minute detox?'),
        content: Text(
          'Only ${_blocked.length} selected app${_blocked.length == 1 ? '' : 's'} '
          'will be returned to Home. Phone, system settings and all other '
          'unselected apps remain available. Stop is always available here.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Start detox'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _device.startDetox(
        blockedPackages: _blocked.toList(),
        durationMinutes: 25,
      );
      await _loadAfterOperation();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not start detox: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAfterOperation() async {
    final status = await _device.detoxStatus();
    if (mounted) setState(() => _status = status);
  }

  Future<void> _pause() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _device.pauseDetox();
      await _loadAfterOperation();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not pause detox: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _device.stopDetox();
      await _loadAfterOperation();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not stop detox: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_android) {
      return Scaffold(
        appBar: AppBar(title: const Text('Digital detox')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'App blocking requires Android Accessibility Services and is '
              'not available on Windows. The focus timer remains available.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final enabled = _status['scheduled'] == true;
    final active = _status['active'] == true;
    final sessionActive = _status['sessionActive'] == true;
    final scheduleActive = _status['scheduleActive'] == true;
    final paused = _status['paused'] == true;
    final permission = _status['accessibilityEnabled'] == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Digital detox')),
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
                    'Optional, on-device app blocking',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Choose the specific apps to block. During a focus session '
                    'only, the service checks the foreground package name and '
                    'returns selected apps to Home. It does not inspect screen '
                    'content or collect app history. Phone, system settings, '
                    'and unselected apps are not blocked.',
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Accessibility permission: ${permission ? 'Enabled' : 'Off'}',
                  ),
                  Text(
                    'Current restrictions: ${active
                        ? 'Active'
                        : paused
                        ? 'Paused for 15 minutes'
                        : 'Inactive'}',
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : _requestAccessibility,
                    child: const Text('Review Accessibility permission'),
                  ),
                  const Divider(),
                  const Text(
                    'Apps to block',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (_apps.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No selectable user apps were returned by Android.',
                      ),
                    ),
                  for (final app in _apps)
                    CheckboxListTile(
                      value: _blocked.contains(app.packageName),
                      onChanged: _busy
                          ? null
                          : (selected) => setState(() {
                              if (selected == true) {
                                _blocked.add(app.packageName);
                              } else {
                                _blocked.remove(app.packageName);
                              }
                            }),
                      title: Text(app.label),
                      subtitle: Text(app.packageName),
                      contentPadding: EdgeInsets.zero,
                    ),
                  FilledButton.tonal(
                    onPressed: _busy ? null : _startSession,
                    child: const Text('Start 25-minute detox'),
                  ),
                  if (active || sessionActive || scheduleActive) ...[
                    OutlinedButton(
                      onPressed: _busy || !active ? null : _pause,
                      child: Text(
                        paused
                            ? 'Restrictions paused'
                            : 'Pause restrictions for 15 minutes',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _stop,
                      child: const Text('Stop all detox'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Daily schedule',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Runs only if Android keeps the Accessibility service '
                    'enabled. Overnight times are supported.',
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _busy ? null : () => _pickTime(true),
                          child: Text('Start · ${_start.format(context)}'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _busy ? null : () => _pickTime(false),
                          child: Text('End · ${_end.format(context)}'),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    value: enabled,
                    onChanged: _busy ? null : _saveSchedule,
                    title: const Text('Enable daily schedule'),
                    contentPadding: EdgeInsets.zero,
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _saveSchedule(enabled),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save selected apps and schedule'),
                  ),
                  if (enabled || sessionActive || scheduleActive)
                    OutlinedButton(
                      onPressed: _busy ? null : _stop,
                      child: const Text('Disable schedule and stop'),
                    ),
                ],
              ),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
