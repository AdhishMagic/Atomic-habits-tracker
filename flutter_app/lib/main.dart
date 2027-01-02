import 'dart:async';

// Compatibility with the pinned Flutter SDK and existing Material widget library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'api.dart';
import 'models.dart';
import 'coach.dart';
import 'analytics.dart';
import 'detox.dart';
import 'device_screens.dart';
import 'device_services.dart';
import 'focus.dart';
import 'spreadsheet.dart';
import 'visuals.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final devices = DeviceServices();
  try {
    await devices.initialize();
  } catch (e) {
    devices.initializationError = e.toString();
  }
  runApp(AtomicHabit(api: CloudflareApi(), devices: devices));
}

class AtomicHabit extends StatelessWidget {
  final TrackerApi api;
  final DeviceServices? devices;
  const AtomicHabit({super.key, required this.api, this.devices});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Spidey Tracker',
    debugShowCheckedModeBanner: false,
    builder: (context, child) => Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: WebMotifPainter()),
        child ?? const SizedBox.shrink(),
      ],
    ),
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: crimson,
        brightness: Brightness.dark,
        surface: panel,
        primary: crimson,
      ),
      scaffoldBackgroundColor: Colors.transparent,
      cardTheme: const CardThemeData(
        color: panel,
        margin: EdgeInsets.symmetric(vertical: 6),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        filled: true,
        fillColor: midnight,
      ),
      navigationBarTheme: const NavigationBarThemeData(backgroundColor: panel),
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: panel,
      ),
    ),
    home: Workspace(api: api, devices: devices),
  );
}

class Workspace extends StatefulWidget {
  final TrackerApi api;
  final DeviceServices? devices;
  const Workspace({super.key, required this.api, this.devices});
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WidgetsBindingObserver {
  bool get isStaging => widget.api.isStaging;

  bool signedIn = false;
  bool busy = true;
  String? error;
  TrackerState? state;
  int selected = 0;
  Timer? syncTimer;
  final email = TextEditingController();
  final password = TextEditingController();
  bool visible = false;
  String? deviceError;
  final coachHistory = <CoachMessage>[];
  bool _callOpen = false;
  bool _reminderSettingsOpen = false;
  ModalRoute<dynamic>? _workspaceRoute;
  String? _queuedCallKey;
  String? _queuedCallAction;
  final pages = const [
    'Today',
    'Tasks',
    'Projects',
    'Coach',
    'Progress',
    'Recovery',
  ];
  final icons = const [
    Icons.today,
    Icons.checklist,
    Icons.folder_outlined,
    Icons.auto_awesome,
    Icons.insights,
    Icons.restore,
  ];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final devices = widget.devices;
    if (devices != null) {
      devices.onIncomingCall = _handleIncomingCall;
      deviceError = devices.initializationError;
    }
    _restore();
    syncTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (signedIn && !busy) refresh();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Capture the route during a normal build dependency pass. Async
    // notification/lifecycle callbacks must not register inherited dependencies.
    _workspaceRoute = ModalRoute.of(context);
  }

  @override
  void dispose() {
    syncTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.devices?.onIncomingCall = null;
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState next) {
    if (next == AppLifecycleState.inactive ||
        next == AppLifecycleState.paused) {
      final devices = widget.devices;
      if (devices?.supportsFullScreenCalls == true) {
        devices!.obscureDeviceLockState();
        if (mounted) setState(() {});
      }
      return;
    }
    if (next == AppLifecycleState.resumed) unawaited(_handleResume());
  }

  Future<void> _handleResume() async {
    final devices = widget.devices;
    await _refreshPrivacyLockState();
    if (!mounted) return;
    if (!(devices?.deviceLocked ?? false) && signedIn && !busy) {
      await refresh();
    }
  }

  Future<void> _refreshPrivacyLockState() async {
    try {
      await widget.devices?.refreshDeviceLockState();
    } catch (_) {
      deviceError =
          'Android lock status could not be checked. Private data stays hidden.';
    }
    if (!mounted) return;
    setState(() {});
  }

  void _handleIncomingCall(String key, String? action) {
    _queuedCallKey = key;
    _queuedCallAction = action;
    final devices = widget.devices;
    if (devices?.supportsFullScreenCalls == true) {
      devices!.obscureDeviceLockState();
      if (mounted) setState(() {});
      unawaited(_refreshPrivacyLockState());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        _tryIncomingCall().catchError((Object e) {
          if (mounted) {
            setState(() => deviceError = 'Could not open incoming call: $e');
          }
        }),
      );
    });
  }

  void setFailure(Object e) {
    if (!mounted) return;
    if (e is ApiException && e.status == 401) {
      signedIn = false;
      state = null;
      selected = 0;
      coachHistory.clear();
      _queuedCallKey = null;
      _queuedCallAction = null;
    }
    error = e is ApiException
        ? e.message
        : 'Connection unavailable. Please retry.';
  }

  Future<void> _restore() async {
    try {
      signedIn = await widget.api.restoreSession();
      if (signedIn) {
        state = TrackerState(await widget.api.request('GET', '/state'));
        unawaited(_syncDeviceReminders());
      }
    } catch (e) {
      setFailure(e);
    }
    if (mounted) {
      setState(() => busy = false);
      unawaited(_tryIncomingCall());
    }
  }

  Future<void> signIn() async {
    if (busy || email.text.trim().isEmpty || password.text.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.login(email.text, password.text);
      signedIn = true;
      password.clear();
      state = TrackerState(await widget.api.request('GET', '/state'));
      unawaited(_syncDeviceReminders());
    } catch (e) {
      setFailure(e);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        unawaited(_tryIncomingCall());
      }
    }
  }

  Future<void> refresh() async {
    if (busy || !signedIn) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      state = TrackerState(await widget.api.request('GET', '/state'));
      unawaited(_syncDeviceReminders());
    } catch (e) {
      setFailure(e);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        unawaited(_tryIncomingCall());
      }
    }
  }

  Future<bool> update(String method, String path, [Json? body]) async {
    if (busy || !signedIn) return false;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.request(method, path, body);
      state = TrackerState(await widget.api.request('GET', '/state'));
      unawaited(_syncDeviceReminders());
      return true;
    } catch (e) {
      setFailure(e);
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> logout() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.logout();
    } catch (_) {
      error =
          'Signed out locally. The server session could not be revoked; it will expire.';
    }
    try {
      await widget.devices?.cancelCallReminders();
    } catch (e) {
      deviceError = 'Could not cancel local reminders during sign-out: $e';
    } finally {
      if (mounted) {
        setState(() {
          signedIn = false;
          state = null;
          selected = 0;
          coachHistory.clear();
          _queuedCallKey = null;
          _queuedCallAction = null;
          busy = false;
        });
      }
    }
  }

  Future<void> _syncDeviceReminders() async {
    final devices = widget.devices, current = state;
    if (devices == null || current == null) return;
    try {
      await devices.syncCallReminders(
        current.tasks,
        coachName: current.coachName,
      );
      if (mounted) {
        setState(() => deviceError = devices.initializationError);
        await _tryIncomingCall();
      }
    } catch (e) {
      if (mounted) setState(() => deviceError = 'Reminder sync failed: $e');
    }
  }

  Future<void> _tryIncomingCall() async {
    if (!mounted ||
        !signedIn ||
        _callOpen ||
        _reminderSettingsOpen ||
        state == null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        _workspaceRoute?.isCurrent != true) {
      return;
    }
    final devices = widget.devices;
    if (devices == null) return;
    if (!devices.callRemindersEnabled) {
      _queuedCallKey = null;
      _queuedCallAction = null;
      return;
    }
    final ready = await devices.readyCalls(state!.tasks);
    final queued = _queuedCallKey;
    final action = _queuedCallAction;
    final key = queued == null
        ? (ready.isEmpty ? null : ready.first)
        : (ready.contains(queued) ? queued : null);
    if (!mounted ||
        !signedIn ||
        _callOpen ||
        _reminderSettingsOpen ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        _workspaceRoute?.isCurrent != true) {
      return;
    }
    _queuedCallKey = null;
    _queuedCallAction = null;
    if (key == null) return;
    if (action == 'snooze1' || action == 'snooze2') {
      final hours = action == 'snooze1' ? 1 : 2;
      _callOpen = true;
      try {
        await devices.snoozeCall(
          key,
          Duration(hours: hours),
          coachName: state!.coachName,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Callback scheduled in $hours ${hours == 1 ? 'hour' : 'hours'}. Task deadline is unchanged.',
              ),
            ),
          );
        }
      } finally {
        _callOpen = false;
      }
      return;
    }
    await _openCall(key, autoAnswer: action == 'answer');
  }

  Future<void> _openCall(
    String key, {
    bool outgoing = false,
    bool autoAnswer = false,
  }) async {
    final current = state;
    if (!signedIn || current == null || !mounted || _callOpen) return;
    // A delayed notification for a completed or deleted task must not ring.
    if (!outgoing &&
        !isStandaloneCall(key) &&
        !current.active.any(
          (task) =>
              task['id'] == key.split('@').first &&
              task['status'] != 'done' &&
              '${task['id']}@${task['due_at']}' == key,
        )) {
      await widget.devices?.markCallSeen(key);
      return;
    }
    setState(() => _callOpen = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => AccountabilityCallScreen(
            callKey: key,
            data: current,
            api: widget.api,
            devices: widget.devices ?? DeviceServices(),
            update: update,
            confirm: confirm,
            history: coachHistory,
            outgoing: outgoing,
            autoAnswer: autoAnswer,
          ),
        ),
      );
    } finally {
      _callOpen = false;
      if (mounted) setState(() {});
    }
    await _handleResume();
  }

  Future<void> _openReminderSettings() async {
    final devices = widget.devices;
    if (!mounted ||
        devices == null ||
        state == null ||
        _reminderSettingsOpen ||
        _callOpen ||
        _workspaceRoute?.isCurrent != true) {
      return;
    }
    final navigator = Navigator.of(context);
    _reminderSettingsOpen = true;
    try {
      final route = MaterialPageRoute<bool>(
        builder: (settingsContext) => ReminderSettingsScreen(
          devices: devices,
          sync: _syncDeviceReminders,
          testCall: () => Navigator.of(settingsContext).pop(true),
        ),
      );
      final test = await navigator.push(route);
      // Wait until the outgoing route and its inherited widgets are disposed.
      await route.completed;
      if (!mounted) return;
      if (test == true) {
        await _openCall('test@${DateTime.now().toIso8601String()}');
      }
    } finally {
      _reminderSettingsOpen = false;
      if (mounted) unawaited(_tryIncomingCall());
    }
  }

  Future<void> _openSpreadsheetTools() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SpreadsheetTools(api: widget.api, refresh: refresh),
      ),
    );
  }

  Future<bool> confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> editTask([Json? row]) async {
    final data = await showDialog<Json>(
      context: context,
      builder: (_) => TaskEditor(row: row, projects: state?.projects ?? []),
    );
    if (data == null || !mounted) return;
    if (row != null) data['expected_updated_at'] = row['updated_at'];
    await update(
      row == null ? 'POST' : 'PATCH',
      row == null ? '/tasks' : '/tasks/${row['id']}',
      data,
    );
  }

  Future<void> editProject([Json? row]) async {
    final data = await showDialog<Json>(
      context: context,
      builder: (_) => ProjectEditor(row: row),
    );
    if (data == null || !mounted) return;
    if (row != null) data['expected_updated_at'] = row['updated_at'];
    await update(
      row == null ? 'POST' : 'PATCH',
      row == null ? '/projects' : '/projects/${row['id']}',
      data,
    );
  }

  Future<void> taskAction(Json task, String action) async {
    final id = text(task, 'id');
    switch (action) {
      case 'edit':
        await editTask(task);
        break;
      case 'detail':
        await details(task);
        break;
      case 'delete':
        if (await confirm('Move to Recovery?', text(task, 'title'))) {
          await update('DELETE', '/tasks/$id', {
            'confirmed': true,
            'expected_updated_at': task['updated_at'],
          });
        }
        break;
      case 'restore':
        if (await confirm('Restore task?', text(task, 'title'))) {
          await update('POST', '/tasks/$id/restore', {
            'confirmed': true,
            'expected_updated_at': task['updated_at'],
          });
        }
        break;
      case 'done':
        if (await confirm('Mark completed?', text(task, 'title'))) {
          await update('PATCH', '/tasks/$id', {
            'status': 'done',
            'expected_updated_at': task['updated_at'],
          });
        }
        break;
      case 'progress':
      case 'pending':
        await update('PATCH', '/tasks/$id', {
          'status': action,
          'expected_updated_at': task['updated_at'],
        });
        break;
    }
  }

  Future<void> details(Json task) async {
    final id = text(task, 'id');
    try {
      final history = await widget.api.request('GET', '/tasks/$id/history');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(text(task, 'title')),
          content: SizedBox(
            width: 500,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(text(task, 'notes', 'No notes')),
                const Divider(),
                const Text(
                  'Subtasks',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                for (final sub in state!.forTask(id))
                  ListTile(
                    leading: Icon(
                      sub['done'] == 1
                          ? Icons.check_circle
                          : Icons.circle_outlined,
                    ),
                    title: Text(text(sub, 'title')),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await update('PATCH', '/subtasks/${sub['id']}', {
                        'done': sub['done'] != 1,
                      });
                    },
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        if (await confirm(
                          'Remove subtask?',
                          text(sub, 'title'),
                        )) {
                          await update('DELETE', '/subtasks/${sub['id']}');
                        }
                      },
                    ),
                  ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add subtask'),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final title = await askText('New subtask', 'Title');
                    if (title != null && title.trim().isNotEmpty) {
                      await update('POST', '/tasks/$id/subtasks', {
                        'title': title.trim(),
                      });
                    }
                  },
                ),
                const Divider(),
                const Text(
                  'History',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                for (final h in (history['history'] as List? ?? []))
                  ListTile(
                    title: Text('${h['event']}'),
                    subtitle: Text('${h['detail']}\n${h['created_at']}'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => setFailure(e));
    }
  }

  Future<String?> askText(
    String heading,
    String label, [
    String initial = '',
  ]) async {
    if (!mounted) return null;
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<String>(
      context: context,
      builder: (_) =>
          _TextPromptDialog(heading: heading, label: label, initial: initial),
    );
    final result = await navigator.push(route);
    await route.completed;
    return result;
  }

  Widget taskTile(Json task) {
    final status = text(task, 'status');
    return Card(
      child: ListTile(
        leading: Icon(
          status == 'done'
              ? Icons.check_circle
              : status == 'progress'
              ? Icons.play_circle_outline
              : Icons.radio_button_unchecked,
          color: status == 'done' ? Colors.greenAccent : ice,
        ),
        title: Text(text(task, 'title')),
        subtitle: Text(
          [
            text(task, 'project'),
            text(task, 'due_at').replaceFirst('T', ' '),
            text(task, 'priority'),
          ].where((x) => x.isNotEmpty).join(' · '),
        ),
        onTap: busy ? null : () => taskAction(task, 'detail'),
        trailing: PopupMenuButton<String>(
          enabled: !busy,
          onSelected: (a) => taskAction(task, a),
          itemBuilder: (_) => [
            if (task['deleted_at'] != null)
              const PopupMenuItem(value: 'restore', child: Text('Restore'))
            else ...[
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              if (status != 'done')
                const PopupMenuItem(value: 'done', child: Text('Complete')),
              if (status == 'pending')
                const PopupMenuItem(value: 'progress', child: Text('Start')),
              if (status != 'pending')
                const PopupMenuItem(value: 'pending', child: Text('Reopen')),
              const PopupMenuItem(
                value: 'delete',
                child: Text('Move to Recovery'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget taskList(List<Json> tasks) => tasks.isEmpty
      ? const Card(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('No tasks here yet.'),
          ),
        )
      : Column(children: tasks.map(taskTile).toList());

  Widget metric(String label, int value) => Expanded(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$value',
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: ice,
              ),
            ),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    ),
  );

  Widget content(TrackerState data) {
    switch (selected) {
      case 0:
        final today = data.today(DateTime.now()),
            done = today.where((t) => t['status'] == 'done').length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'YOUR DAY · ${istDay(DateTime.now())}',
                      style: const TextStyle(
                        color: ice,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Make today count.',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: today.isEmpty ? 0 : done / today.length,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                metric('Scheduled', today.length),
                metric('Completed', done),
                metric(
                  'Open',
                  data.active.where((t) => t['status'] != 'done').length,
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Today',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            taskList(today),
          ],
        );
      case 1:
        return taskList(data.active);
      case 2:
        return Column(
          children: [
            if (data.projects.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Create your first project.'),
                ),
              ),
            for (final p in data.projects)
              Card(
                child: ListTile(
                  title: Text(text(p, 'name')),
                  subtitle: Text(
                    '${data.forProject(text(p, 'id')).length} tasks · ${text(p, 'description')}',
                  ),
                  onTap: busy ? null : () => editProject(p),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'edit') {
                        await editProject(p);
                        return;
                      }
                      final n = data.tasks
                          .where((t) => t['project_id'] == p['id'])
                          .length;
                      if (await confirm(
                        'Remove project?',
                        'All $n linked tasks will be preserved and unlinked.',
                      )) {
                        await update('DELETE', '/projects/${p['id']}', {
                          'confirmed': true,
                          'expected_updated_at': p['updated_at'],
                          'expected_task_count': n,
                        });
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Remove')),
                    ],
                  ),
                ),
              ),
            const Card(
              child: ListTile(
                title: Text('Recent activity'),
                subtitle: Text('Latest task updates'),
              ),
            ),
            for (final event in data.reportHistory.take(30))
              Card(
                child: ListTile(
                  title: Text(
                    '${text(event, 'event')} · ${text(data.tasks.firstWhere((task) => task['id'] == event['task_id'], orElse: () => {}), 'title', 'Task')}',
                  ),
                  subtitle: Text(text(event, 'created_at')),
                ),
              ),
            const Card(
              child: ListTile(
                title: Text('Daily check-ins'),
                subtitle: Text('Recent moods and reflections'),
              ),
            ),
            for (final checkin in data.checkins.take(7))
              Card(
                child: ListTile(
                  title: Text(
                    '${text(checkin, 'day')} · ${text(checkin, 'mood')}',
                  ),
                  subtitle: Text(text(checkin, 'reflection')),
                ),
              ),
          ],
        );
      case 3:
        return CheckIn(
          data: data,
          busy: busy,
          request: widget.api.request,
          update: update,
          askText: askText,
          confirm: confirm,
          history: coachHistory,
          active: !_callOpen && !(widget.devices?.deviceLocked ?? false),
          onCall: () => _openCall(
            'manual@${DateTime.now().toIso8601String()}',
            outgoing: true,
          ),
          onReminders: _openReminderSettings,
        );
      case 4:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [AnalyticsCharts(data: data)],
        );
      case 5:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : _openSpreadsheetTools,
              icon: const Icon(Icons.table_view),
              label: const Text('Import, export, and archive with Excel'),
            ),
            taskList(data.recovery),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget loginView() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset(
                      'assets/logo.png',
                      width: 64,
                      height: 64,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  isStaging ? 'Spidey Tracker Preview' : 'Spidey Tracker',
                  style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
                ),
                Text(
                  isStaging ? 'Staging test account' : 'Private workspace',
                  style: const TextStyle(color: ice),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                  autocorrect: false,
                  enabled: !busy,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: password,
                  obscureText: !visible,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => visible = !visible),
                      icon: Icon(
                        visible ? Icons.visibility_off : Icons.visibility,
                      ),
                    ),
                  ),
                  enabled: !busy,
                  onSubmitted: (_) => signIn(),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: busy ? null : signIn,
                  child: Text(busy ? 'Please wait…' : 'Sign in'),
                ),
                const SizedBox(height: 8),
                Text(
                  isStaging
                      ? 'Use a separate staging-only test account. It does not use your production login or data.'
                      : 'For account setup or recovery, use your existing private website.',
                  style: TextStyle(fontSize: 12, color: ice),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final locked = widget.devices?.deviceLocked ?? false;
    // Keep the workspace mounted while Android permission dialogs or keyguard
    // obscure it. Destroying a live chat/focus tree underneath an open modal
    // can invalidate inherited-widget dependencies and lose the current draft.
    return Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: !locked,
          maintainState: true,
          child: _buildWorkspace(context),
        ),
        if (locked)
          Scaffold(
            backgroundColor: midnight,
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_outline, size: 48, color: ice),
                      const SizedBox(height: 16),
                      const Text(
                        'Your tasks stay private while your phone is locked.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (deviceError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          deviceError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ],
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => unawaited(_handleResume()),
                        child: const Text('Check lock status'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildWorkspace(BuildContext context) {
    if (!signedIn) return Scaffold(body: loginView());
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 800;
        return Scaffold(
          appBar: selected == 3
              ? null
              : AppBar(
                  title: Row(
                    children: [
                      Image.asset('assets/logo.png', width: 32),
                      const SizedBox(width: 10),
                      Text(pages[selected]),
                    ],
                  ),
                  actions: [
                    IconButton(
                      tooltip: 'Focus timer',
                      onPressed: widget.devices == null
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    FocusTimerScreen(devices: widget.devices!),
                              ),
                            ),
                      icon: const Icon(Icons.timer_outlined),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Tools',
                      onSelected: (action) {
                        switch (action) {
                          case 'spreadsheet':
                            unawaited(_openSpreadsheetTools());
                            break;
                          case 'reminders':
                            unawaited(_openReminderSettings());
                            break;
                          case 'detox':
                            Navigator.push<void>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const DetoxScreen(),
                              ),
                            );
                            break;
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'spreadsheet',
                          child: Text('Excel import and export'),
                        ),
                        PopupMenuItem(
                          value: 'reminders',
                          child: Text('Reminders and calls'),
                        ),
                        PopupMenuItem(
                          value: 'detox',
                          child: Text('Digital detox'),
                        ),
                      ],
                    ),
                    IconButton(
                      tooltip: 'Sync',
                      onPressed: busy ? null : refresh,
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      tooltip: 'Sign out',
                      onPressed: busy ? null : logout,
                      icon: const Icon(Icons.logout),
                    ),
                  ],
                ),
          floatingActionButton: selected <= 2
              ? FloatingActionButton.extended(
                  onPressed: busy
                      ? null
                      : selected == 2
                      ? () => editProject()
                      : () => editTask(),
                  icon: const Icon(Icons.add),
                  label: Text(selected == 2 ? 'Add project' : 'Add task'),
                )
              : null,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: selected,
                  labelBehavior:
                      NavigationDestinationLabelBehavior.onlyShowSelected,
                  onDestinationSelected: (i) => setState(() => selected = i),
                  destinations: [
                    for (int i = 0; i < pages.length; i++)
                      NavigationDestination(
                        icon: Icon(icons[i]),
                        label: pages[i],
                      ),
                  ],
                ),
          body: Row(
            children: [
              if (wide)
                NavigationRail(
                  extended: true,
                  selectedIndex: selected,
                  onDestinationSelected: (i) => setState(() => selected = i),
                  destinations: [
                    for (int i = 0; i < pages.length; i++)
                      NavigationRailDestination(
                        icon: Icon(icons[i]),
                        label: Text(pages[i]),
                      ),
                  ],
                ),
              Expanded(
                child: Column(
                  children: [
                    if (busy) const LinearProgressIndicator(),
                    if (error != null)
                      MaterialBanner(
                        content: Text(error!),
                        actions: [
                          TextButton(
                            onPressed: busy ? null : refresh,
                            child: const Text('Retry'),
                          ),
                          if (deviceError != null)
                            MaterialBanner(
                              content: Text(deviceError!),
                              actions: [
                                TextButton(
                                  onPressed: _syncDeviceReminders,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    Expanded(
                      child: state == null
                          ? const Center(
                              child: Text(
                                'Reconnect to load your private tasks.',
                              ),
                            )
                          : selected == 3
                          ? SafeArea(
                              top: true,
                              bottom: false,
                              child: content(state!),
                            )
                          : RefreshIndicator(
                              onRefresh: refresh,
                              child: ListView(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  90,
                                ),
                                children: [content(state!)],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// The dialog owns its controller until its exit animation is finished.
class _TextPromptDialog extends StatefulWidget {
  final String heading, label, initial;
  const _TextPromptDialog({
    required this.heading,
    required this.label,
    required this.initial,
  });
  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController controller;
  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.heading),
    content: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: widget.label),
      autofocus: true,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, controller.text),
        child: const Text('Save'),
      ),
    ],
  );
}

class TaskEditor extends StatefulWidget {
  final Json? row;
  final List<Json> projects;
  const TaskEditor({super.key, this.row, required this.projects});
  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  final form = GlobalKey<FormState>();
  late final TextEditingController title, notes;
  late String start, due, priority, color, project;
  static const colors = ['mint', 'violet', 'amber', 'blue', 'rose'];
  @override
  void initState() {
    super.initState();
    final r = widget.row ?? {};
    title = TextEditingController(text: text(r, 'title'));
    notes = TextEditingController(text: text(r, 'notes'));
    start = text(r, 'starts_at');
    due = text(r, 'due_at');
    priority = text(r, 'priority', 'normal');
    color = text(r, 'color', 'mint');
    project = text(r, 'project_id');
    if (!widget.projects.any((p) => p['id'] == project)) project = '';
  }

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> pick(bool isDue) async {
    final initial =
        DateTime.tryParse(isDue ? due : start) ?? istNow(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
    );
    if (time != null && mounted) {
      setState(() {
        final value = localSchedule(date, time.hour, time.minute);
        if (isDue) {
          due = value;
        } else {
          start = value;
        }
      });
    }
  }

  Widget dateRow(String label, String value, bool isDue) => Row(
    children: [
      Expanded(
        child: OutlinedButton(
          onPressed: () => pick(isDue),
          child: Text(
            value.isEmpty
                ? label
                : '$label: ${value.replaceFirst('T', ' ')} IST',
          ),
        ),
      ),
      IconButton(
        onPressed: () => setState(() {
          if (isDue) {
            due = '';
          } else {
            start = '';
          }
        }),
        icon: const Icon(Icons.clear),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.row == null ? 'Add task' : 'Edit task'),
    content: SizedBox(
      width: 450,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: title,
                maxLength: 160,
                decoration: const InputDecoration(labelText: 'Task'),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Enter a title' : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: notes,
                maxLength: 4000,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              DropdownButtonFormField<String>(
                initialValue: project,
                decoration: const InputDecoration(labelText: 'Project'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('None')),
                  for (final p in widget.projects)
                    DropdownMenuItem(
                      value: text(p, 'id'),
                      child: Text(
                        text(p, 'name'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => project = v ?? ''),
                isExpanded: true,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: priority,
                decoration: const InputDecoration(labelText: 'Priority'),
                items: ['high', 'normal', 'low']
                    .map((x) => DropdownMenuItem(value: x, child: Text(x)))
                    .toList(),
                onChanged: (v) => setState(() => priority = v ?? 'normal'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: color,
                decoration: const InputDecoration(labelText: 'Color'),
                items: colors
                    .map((x) => DropdownMenuItem(value: x, child: Text(x)))
                    .toList(),
                onChanged: (v) => setState(() => color = v ?? 'mint'),
              ),
              dateRow('Start', start, false),
              dateRow('Due', due, true),
              if (start.isNotEmpty &&
                  due.isNotEmpty &&
                  start.compareTo(due) > 0)
                const Text(
                  'Due must follow start.',
                  style: TextStyle(color: Colors.redAccent),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!form.currentState!.validate() ||
              (start.isNotEmpty &&
                  due.isNotEmpty &&
                  start.compareTo(due) > 0)) {
            return;
          }
          Navigator.pop(context, {
            'title': title.text.trim(),
            'notes': notes.text,
            'starts_at': start,
            'due_at': due,
            'priority': priority,
            'color': color,
            'project_id': project.isEmpty ? null : project,
            'project': project.isEmpty
                ? ''
                : text(
                    widget.projects.firstWhere((p) => p['id'] == project),
                    'name',
                  ),
          });
        },
        child: const Text('Save'),
      ),
    ],
  );
}

class ProjectEditor extends StatefulWidget {
  final Json? row;
  const ProjectEditor({super.key, this.row});
  @override
  State<ProjectEditor> createState() => _ProjectEditorState();
}

class _ProjectEditorState extends State<ProjectEditor> {
  late final TextEditingController name, description;
  late String color;
  final form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    final r = widget.row ?? {};
    name = TextEditingController(text: text(r, 'name'));
    description = TextEditingController(text: text(r, 'description'));
    color = text(r, 'color', 'mint');
  }

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.row == null ? 'Add project' : 'Edit project'),
    content: SizedBox(
      width: 420,
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: name,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Enter a name' : null,
            ),
            TextFormField(
              controller: description,
              maxLength: 1000,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            DropdownButtonFormField<String>(
              initialValue: color,
              decoration: const InputDecoration(labelText: 'Color'),
              items: _TaskEditorState.colors
                  .map((x) => DropdownMenuItem(value: x, child: Text(x)))
                  .toList(),
              onChanged: (v) => setState(() => color = v ?? 'mint'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, {
              'name': name.text.trim(),
              'description': description.text,
              'color': color,
            });
          }
        },
        child: const Text('Save'),
      ),
    ],
  );
}

class CoachPreferencesPanel extends StatefulWidget {
  final TrackerState data;
  final bool busy;
  final Future<bool> Function(String, String, [Json?]) update;
  final Future<Json> Function(String, String, [Json?]) request;
  final Future<String?> Function(String, String, [String]) askText;
  final Future<bool> Function(String, String) confirm;
  const CoachPreferencesPanel({
    super.key,
    required this.data,
    required this.busy,
    required this.update,
    required this.request,
    required this.askText,
    required this.confirm,
  });
  @override
  State<CoachPreferencesPanel> createState() => _CheckInState();
}

class _CheckInState extends State<CoachPreferencesPanel> {
  final reflection = TextEditingController();
  String mood = 'okay';
  late String name, tone;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    name = widget.data.coachName;
    tone = text(widget.data.coachPreferences, 'tone', 'friendly');
    for (final c in widget.data.checkins) {
      if (c['day'] == istDay(DateTime.now())) {
        mood = text(c, 'mood', 'okay');
        reflection.text = text(c, 'reflection');
        break;
      }
    }
  }

  @override
  void dispose() {
    reflection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.busy || saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: ListTile(
            leading: Image.asset('assets/logo.png', width: 48),
            title: Text(name),
            subtitle: Text('Daily check-in · $tone'),
            trailing: IconButton(
              tooltip: 'Rename coach',
              onPressed: busy
                  ? null
                  : () async {
                      final result = await widget.askText(
                        'Rename coach',
                        'Name',
                        name,
                      );
                      if (!mounted || result == null || result.trim().isEmpty) {
                        return;
                      }
                      if (!await widget.confirm(
                            'Rename coach?',
                            result.trim(),
                          ) ||
                          !mounted) {
                        return;
                      }
                      setState(() => saving = true);
                      try {
                        final saved = await widget.update(
                          'POST',
                          '/coach/name',
                          {'coach_name': result.trim(), 'confirmed': true},
                        );
                        if (mounted && saved) {
                          setState(
                            () => name = result.trim() == 'Atomic Habit'
                                ? 'Spidey'
                                : result.trim(),
                          );
                        }
                      } finally {
                        if (mounted) setState(() => saving = false);
                      }
                    },
              icon: const Icon(Icons.edit),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'How are you feeling?',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final m in ['great', 'good', 'okay', 'hard', 'rough'])
              ChoiceChip(
                label: Text(m),
                selected: mood == m,
                onSelected: (_) => setState(() => mood = m),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: reflection,
          maxLength: 4000,
          maxLines: 5,
          decoration: const InputDecoration(labelText: 'Reflection'),
        ),
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  if (await widget.confirm(
                    'Save check-in?',
                    'Your mood and reflection will be saved.',
                  )) {
                    if (!mounted) return;
                    final value = reflection.text;
                    setState(() => saving = true);
                    try {
                      await widget.update('POST', '/checkin', {
                        'day': istDay(DateTime.now()),
                        'mood': mood,
                        'reflection': value,
                      });
                    } finally {
                      if (mounted) setState(() => saving = false);
                    }
                  }
                },
          child: const Text('Save check-in'),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: DropdownButtonFormField<String>(
              initialValue: tone,
              decoration: const InputDecoration(
                labelText: 'Coaching personality',
              ),
              items: [
                'friendly',
                'humble',
                'sarcastic',
                'strict',
              ].map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
              onChanged: busy
                  ? null
                  : (value) async {
                      if (value != null) {
                        setState(() => saving = true);
                        try {
                          final saved = await widget
                              .update('POST', '/coach/preferences', {
                                'tone': value,
                                'inspiration': text(
                                  widget.data.coachPreferences,
                                  'inspiration',
                                  'general',
                                ),
                              });
                          if (mounted && saved) setState(() => tone = value);
                        } finally {
                          if (mounted) setState(() => saving = false);
                        }
                      }
                    },
            ),
          ),
        ),
      ],
    );
  }
}

class CheckIn extends StatelessWidget {
  final TrackerState data;
  final bool busy;
  final Future<bool> Function(String, String, [Json?]) update;
  final Future<Json> Function(String, String, [Json?]) request;
  final Future<String?> Function(String, String, [String]) askText;
  final Future<bool> Function(String, String) confirm;
  final List<CoachMessage> history;
  final bool active;
  final Future<void> Function() onCall, onReminders;
  const CheckIn({
    super.key,
    required this.data,
    required this.busy,
    required this.update,
    required this.request,
    required this.askText,
    required this.confirm,
    required this.history,
    required this.active,
    required this.onCall,
    required this.onReminders,
  });
  @override
  Widget build(BuildContext context) => TypedCoach(
    data: data,
    busy: busy,
    update: update,
    confirm: confirm,
    request: request,
    history: history,
    onCall: onCall,
    active: active,
    onSettings: () async {
      final navigator = Navigator.of(context);
      final route = ModalBottomSheetRoute<bool>(
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        isScrollControlled: true,
        backgroundColor: panel,
        modalBarrierColor: Colors.black54,
        barrierLabel: MaterialLocalizations.of(
          context,
        ).modalBarrierDismissLabel,
        builder: (sheet) => SafeArea(
          child: FractionallySizedBox(
            heightFactor: .85,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                20 + MediaQuery.viewInsetsOf(sheet).bottom,
              ),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Coach settings',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(sheet),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                ListTile(
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Reminders and calls'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheet, true),
                ),
                CoachPreferencesPanel(
                  data: data,
                  busy: busy,
                  update: update,
                  request: request,
                  askText: askText,
                  confirm: confirm,
                ),
              ],
            ),
          ),
        ),
      );
      final openReminders = await navigator.push(route);
      await route.completed;
      if (openReminders == true) await onReminders();
    },
  );
}
