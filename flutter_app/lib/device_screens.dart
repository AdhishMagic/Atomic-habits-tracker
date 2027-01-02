import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
      if (!mounted) return;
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
                  'screen while the app is active. When closed, use Answer or '
                  'In 1/2 hours on the notification. During the call you can ask '
                  'to be called back later. Timing depends on OS settings.',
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
  final List<CoachMessage>? history;
  final bool outgoing, autoAnswer;
  const AccountabilityCallScreen({
    super.key,
    required this.callKey,
    required this.data,
    required this.api,
    required this.devices,
    required this.update,
    required this.confirm,
    this.history,
    this.outgoing = false,
    this.autoAnswer = false,
  });

  @override
  State<AccountabilityCallScreen> createState() =>
      _AccountabilityCallScreenState();
}

class _AccountabilityCallScreenState extends State<AccountabilityCallScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Timer? _clock;
  Timer? _ringTimeout;
  DateTime? _started;
  bool _answered = false;
  bool _deviceLocked = true;
  bool _allowPop = false;
  bool _closed = false;
  bool _deferred = false;
  bool _snoozing = false;
  int _elapsed = 0;
  String? _error;
  late final AnimationController _ring;
  ModalRoute<dynamic>? _callRoute;
  String get _taskId => widget.callKey.split('@').first;
  String get _coachName => widget.data.coachName;
  bool get _realTask => !widget.outgoing && !isStandaloneCall(widget.callKey);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ring = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    );
    _deviceLocked = widget.devices.supportsFullScreenCalls;
    if (widget.outgoing || widget.autoAnswer) {
      _answered = true;
      if (!_deviceLocked) _startClock();
    } else {
      _ring.repeat(reverse: true);
      unawaited(_startRinging());
      _ringTimeout = Timer(const Duration(seconds: 45), _close);
    }
    unawaited(_refreshDeviceLockState());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _callRoute = ModalRoute.of(context);
  }

  static const _ringChannel = MethodChannel('atomic_habit/call');

  Future<void> _startRinging() async {
    try {
      await HapticFeedback.mediumImpact();
      await _ringChannel.invokeMethod<void>('ring');
    } catch (_) {
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }
    if (!mounted || _answered || _closed) await _stopRinging();
  }

  Future<void> _stopRinging() async {
    try {
      await _ringChannel.invokeMethod<void>('stop');
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (widget.devices.supportsFullScreenCalls) {
        widget.devices.obscureDeviceLockState();
        if (mounted) setState(() => _deviceLocked = true);
      }
      unawaited(_stopRinging());
      return;
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshDeviceLockState());
    } else {
      unawaited(_stopRinging());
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
    if (_started != null) return;
    _started = DateTime.now();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      final started = _started;
      if (started != null && mounted) {
        setState(() => _elapsed = DateTime.now().difference(started).inSeconds);
      }
    });
  }

  void _answer() {
    if (_answered || _closed || !mounted) return;
    _ringTimeout?.cancel();
    _ring.stop();
    unawaited(_stopRinging());
    setState(() => _answered = true);
    if (!_deviceLocked) _startClock();
  }

  Future<void> _markSeen() async {
    if (_deferred || _snoozing || widget.outgoing) return;
    try {
      await widget.devices.markCallSeen(widget.callKey);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Call receipt could not be saved: $error');
      }
    }
  }

  Future<DateTime> _snooze(Duration duration) async {
    _snoozing = true;
    try {
      final at = await widget.devices.snoozeCall(
        widget.callKey,
        duration,
        coachName: widget.data.coachName,
      );
      _deferred = true;
      return at;
    } finally {
      _snoozing = false;
    }
  }

  Future<void> _close() async {
    if (_closed || !mounted || _callRoute?.isCurrent != true) return;
    _closed = true;
    _ringTimeout?.cancel();
    _clock?.cancel();
    _ring.stop();
    await _stopRinging();
    _error = null;
    await _markSeen();
    if (!mounted || _error != null) {
      _closed = false;
      return;
    }
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && _callRoute?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _ringTimeout?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _ring.dispose();
    unawaited(_stopRinging());
    if (!_closed && !_deferred && !_snoozing && !widget.outgoing) {
      unawaited(_markSeen());
    }
    super.dispose();
  }

  Widget _circleButton(
    String label,
    IconData icon,
    Color color,
    VoidCallback action,
  ) => Semantics(
    button: true,
    label: label,
    child: IconButton.filled(
      tooltip: label,
      onPressed: action,
      style: IconButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        minimumSize: const Size(72, 72),
      ),
      icon: Icon(icon, size: 30),
    ),
  );

  Widget _avatar(double size) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: panel,
      border: Border.all(color: crimson, width: 2),
      boxShadow: [
        BoxShadow(color: crimson.withValues(alpha: .30), blurRadius: 28),
      ],
    ),
    child: ClipOval(child: Image.asset('assets/logo.png', fit: BoxFit.cover)),
  );

  @override
  Widget build(BuildContext context) {
    final name = _coachName;
    final time =
        '${(_elapsed ~/ 60).toString().padLeft(2, '0')}:${(_elapsed % 60).toString().padLeft(2, '0')}';
    final privateView = Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _avatar(112),
            const SizedBox(height: 20),
            Text(
              _answered ? 'Call connected' : '$name is calling',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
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
      ),
    );
    final answeredView = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              _avatar(52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(time, style: const TextStyle(color: ice)),
                  ],
                ),
              ),
              _circleButton('End call', Icons.call_end, crimson, _close),
            ],
          ),
        ),
        Expanded(
          child: TypedCoach(
            data: widget.data,
            busy: false,
            update: widget.update,
            confirm: widget.confirm,
            request: widget.api.request,
            initialVoice: true,
            callMode: true,
            active: !_deviceLocked && !_closed,
            onSnooze: _snooze,
            onCallbackScheduled: _close,
            history: widget.history,
            taskId: _realTask ? _taskId : null,
          ),
        ),
      ],
    );
    final incomingView = Column(
      children: [
        const Spacer(),
        AnimatedBuilder(
          animation: _ring,
          builder: (context, child) {
            final scale = MediaQuery.disableAnimationsOf(context)
                ? 1.0
                : 1 + _ring.value * .16;
            return Transform.scale(scale: scale, child: child);
          },
          child: _avatar(132),
        ),
        const SizedBox(height: 20),
        Text(
          name,
          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _error!,
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        const Spacer(),
        Padding(
          padding: const EdgeInsets.fromLTRB(30, 12, 30, 54),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _circleButton('Decline', Icons.call_end, crimson, _close),
              _circleButton(
                'Answer',
                Icons.call,
                const Color(0xff248657),
                _answer,
              ),
            ],
          ),
        ),
      ],
    );

    return PopScope(
      canPop: !_deviceLocked || _allowPop,
      child: Scaffold(
        backgroundColor: midnight,
        body: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: WebMotifPainter()),
            SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // A permission dialogue or keyguard transition must not
                  // destroy the connected chat or its microphone preference.
                  // Offstage content remains invisible and non-interactive.
                  Visibility(
                    visible: !_deviceLocked,
                    maintainState: true,
                    child: _answered ? answeredView : incomingView,
                  ),
                  if (_deviceLocked)
                    ColoredBox(color: midnight, child: privateView),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
