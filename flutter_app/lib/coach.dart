import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import 'api.dart';
import 'models.dart';
import 'visuals.dart';

class CoachProposal {
  final String description, method, path;
  final Json body;
  const CoachProposal(this.description, this.method, this.path, this.body);
}

String? coachDate(String value, {DateTime? now, String defaultTime = '23:59'}) {
  final input = value.trim().toLowerCase();
  final match = RegExp(
    r'^(today|tomorrow|\d{4}-\d{2}-\d{2})(?:\s+(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?)?$',
  ).firstMatch(input);
  if (match == null) return null;
  final current = now ?? DateTime.now();
  DateTime date;
  if (match[1] == 'today') {
    date = current;
  } else if (match[1] == 'tomorrow') {
    date = current.add(const Duration(days: 1));
  } else {
    final parsed = DateTime.tryParse('${match[1]}T00:00:00');
    if (parsed == null ||
        parsed.toIso8601String().substring(0, 10) != match[1]) {
      return null;
    }
    date = parsed;
  }
  var hour = int.parse(defaultTime.substring(0, 2));
  var minute = int.parse(defaultTime.substring(3, 5));
  if (match[2] != null) {
    hour = int.parse(match[2]!);
    minute = int.parse(match[3] ?? '0');
    if (match[4] != null) {
      if (hour < 1 || hour > 12) return null;
      hour = hour % 12 + (match[4] == 'pm' ? 12 : 0);
    }
    if (hour > 23 || minute > 59) return null;
  }
  return localSchedule(date, hour, minute);
}

String _clean(String value) => value
    .trim()
    .replaceAll(RegExp(r'''^["“']|["”']$'''), '')
    .replaceAll(RegExp(r'[.!?]+$'), '');

List<Json> _matches(String name, List<Json> rows, String field) {
  final query = _clean(name).toLowerCase();
  final exact = rows
      .where(
        (row) =>
            text(row, field).toLowerCase() == query || text(row, 'id') == query,
      )
      .toList();
  if (exact.isNotEmpty) return exact;
  if (query.length < 3) return const [];
  return rows
      .where((row) => text(row, field).toLowerCase().contains(query))
      .toList();
}

CoachProposal? proposeCoach(String phrase, TrackerState data) {
  final input = _clean(phrase).replaceFirst(
    RegExp(r'^(?:please|could you|can you|would you)\s+', caseSensitive: false),
    '',
  );
  final command = input.toLowerCase();
  if (RegExp(r'^(?:do not|don.t|never|cancel|stop)\b').hasMatch(command)) {
    return null;
  }
  final createProject = RegExp(
    r'^(?:create|add|make|new)\s+(?:a\s+)?project(?:\s+(?:called|named))?\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (createProject != null) {
    final name = _clean(createProject[1]!);
    if (name.isEmpty || name.length > 80) return null;
    if (data.projects.any(
      (project) => text(project, 'name').toLowerCase() == name.toLowerCase(),
    )) {
      return null;
    }
    return CoachProposal('Create project “$name”', 'POST', '/projects', {
      'name': name,
      'description': '',
      'color': 'mint',
    });
  }

  final createTask = RegExp(
    r'^(?:create|add|make|new|schedule)\s+(?:a\s+)?task(?:\s+(?:called|named))?\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (createTask != null) {
    var title = _clean(createTask[1]!);
    var due = '';
    var starts = '';
    var projectName = '';
    final dueMatch = RegExp(
      r'\s+(?:due|by|for)\s+(today|tomorrow|\d{4}-\d{2}-\d{2})(?:\s+(?:at\s+)?\d{1,2}(?::\d{2})?\s*(?:am|pm)?)?$',
      caseSensitive: false,
    ).firstMatch(title);
    if (dueMatch != null) {
      final dateText = title
          .substring(dueMatch.start)
          .trim()
          .replaceFirst(
            RegExp(r'^(?:due|by|for)\s+', caseSensitive: false),
            '',
          );
      final parsed = coachDate(dateText);
      if (parsed == null) return null;
      due = parsed;
      title = title.substring(0, dueMatch.start).trim();
    }
    final startMatch = RegExp(
      r'\s+starting\s+(today|tomorrow|\d{4}-\d{2}-\d{2})(?:\s+(?:at\s+)?\d{1,2}(?::\d{2})?\s*(?:am|pm)?)?$',
      caseSensitive: false,
    ).firstMatch(title);
    if (startMatch != null) {
      final parsed = coachDate(
        title.substring(startMatch.start).trim().substring(8),
        defaultTime: '09:00',
      );
      if (parsed == null ||
          (due.isNotEmpty &&
              DateTime.parse(parsed).isAfter(DateTime.parse(due)))) {
        return null;
      }
      starts = parsed;
      title = title.substring(0, startMatch.start).trim();
    }
    final projectMatch = RegExp(
      r'\s+(?:in|under)\s+(?:the\s+)?project\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(title);
    if (projectMatch != null) {
      projectName = _clean(projectMatch[1]!);
      title = title.substring(0, projectMatch.start).trim();
    }
    if (title.isEmpty || title.length > 160) return null;
    Json? project;
    if (projectName.isNotEmpty) {
      final projects = _matches(projectName, data.projects, 'name');
      if (projects.length != 1) return null;
      project = projects.single;
    }
    return CoachProposal(
      'Create task “$title”${due.isNotEmpty ? ' due ${due.replaceFirst('T', ' ')}' : ''}',
      'POST',
      '/tasks',
      {
        'title': title,
        'starts_at': starts,
        'due_at': due,
        if (project != null) ...{
          'project_id': project['id'],
          'project': text(project, 'name'),
        },
      },
    );
  }

  final tone = RegExp(
    r'^(?:be|talk to me in|use)\s+(friendly|humble|strict|sarcastic)(?:\s+tone)?$',
    caseSensitive: false,
  ).firstMatch(input);
  if (tone != null) {
    final selected = tone[1]!.toLowerCase();
    return CoachProposal(
      'Use the $selected coaching tone',
      'POST',
      '/coach/preferences',
      {
        'tone': selected,
        'inspiration': text(data.coachPreferences, 'inspiration', 'general'),
      },
    );
  }

  final coachName = RegExp(
    r'^(?:rename yourself(?: to)?|rename coach to|call yourself)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (coachName != null) {
    final name = _clean(coachName[1]!);
    if (name.isEmpty || name.length > 40) return null;
    return CoachProposal('Rename coach to “$name”', 'POST', '/coach/name', {
      'coach_name': name,
      'confirmed': true,
    });
  }

  final remember = RegExp(
    r'^(?:call me|my name is)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (remember != null) {
    final name = _clean(remember[1]!);
    if (name.isEmpty || name.length > 60) return null;
    return CoachProposal(
      'Remember your preferred name',
      'POST',
      '/coach/profile',
      {
        'name': name,
        'notes': text(data.coachProfile, 'notes'),
        'confirmed': true,
      },
    );
  }
  final coachingNote = RegExp(
    r'^remember(?: that)?\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (coachingNote != null) {
    final newNote = _clean(coachingNote[1]!);
    final existing = text(data.coachProfile, 'notes');
    final notes = [
      existing,
      newNote,
    ].where((item) => item.isNotEmpty).join('\n');
    if (newNote.isEmpty || notes.length > 1200) return null;
    return CoachProposal('Save this coaching note', 'POST', '/coach/profile', {
      'name': text(data.coachProfile, 'name'),
      'notes': notes,
      'confirmed': true,
    });
  }
  if (RegExp(
    r'^forget (?:my )?(?:coaching notes?|everything|what you remember(?: about me)?)$',
    caseSensitive: false,
  ).hasMatch(input)) {
    final forgetAll =
        command.contains('everything') || command.contains('what you remember');
    return CoachProposal(
      'Clear saved coaching notes${forgetAll ? ' and preferred name' : ''}',
      'POST',
      '/coach/profile',
      {
        'name': forgetAll ? '' : text(data.coachProfile, 'name'),
        'notes': '',
        'confirmed': true,
      },
    );
  }

  final projectDelete = RegExp(
    r'^(?:delete|remove)\s+(?:the\s+)?project\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (projectDelete != null) {
    final projects = _matches(projectDelete[1]!, data.projects, 'name');
    if (projects.length != 1) return null;
    final project = projects.single;
    final count = data.tasks
        .where((task) => task['project_id'] == project['id'])
        .length;
    return CoachProposal(
      'Remove project “${text(project, 'name')}” and preserve/unlink its $count tasks',
      'DELETE',
      '/projects/${text(project, 'id')}',
      {
        'confirmed': true,
        'expected_updated_at': project['updated_at'],
        'expected_task_count': count,
      },
    );
  }
  final projectRename = RegExp(
    r'^(?:rename|change the name of)\s+(?:the\s+)?project\s+(.+?)\s+to\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (projectRename != null) {
    final projects = _matches(projectRename[1]!, data.projects, 'name');
    final name = _clean(projectRename[2]!);
    if (projects.length != 1 || name.isEmpty || name.length > 80) return null;
    final project = projects.single;
    return CoachProposal(
      'Rename project “${text(project, 'name')}” to “$name”',
      'PATCH',
      '/projects/${text(project, 'id')}',
      {
        'name': name,
        'description': text(project, 'description'),
        'color': text(project, 'color', 'mint'),
        'expected_updated_at': project['updated_at'],
      },
    );
  }
  final projectDescription = RegExp(
    r'^(?:update|set|change)\s+project\s+(.+?)\s+description\s+(?:to\s+)?(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (projectDescription != null) {
    final projects = _matches(projectDescription[1]!, data.projects, 'name');
    final description = _clean(projectDescription[2]!);
    if (projects.length != 1 || description.length > 1000) return null;
    final project = projects.single;
    return CoachProposal(
      'Update description for project “${text(project, 'name')}”',
      'PATCH',
      '/projects/${text(project, 'id')}',
      {
        'name': text(project, 'name'),
        'description': description,
        'color': text(project, 'color', 'mint'),
        'expected_updated_at': project['updated_at'],
      },
    );
  }

  final restore = RegExp(
    r'^restore\s+(?:task\s+)?(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (restore != null) {
    final tasks = _matches(restore[1]!, data.recovery, 'title');
    if (tasks.length != 1) return null;
    final task = tasks.single;
    return CoachProposal(
      'Restore task “${text(task, 'title')}” from Recovery',
      'POST',
      '/tasks/${text(task, 'id')}/restore',
      {'confirmed': true, 'expected_updated_at': task['updated_at']},
    );
  }

  final moveProject = RegExp(
    r'^(?:move|assign|link)\s+task\s+(.+?)\s+(?:to|into|under)\s+(?:the\s+)?project\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (moveProject != null) {
    final tasks = _matches(moveProject[1]!, data.active, 'title');
    final projects = _matches(moveProject[2]!, data.projects, 'name');
    if (tasks.length != 1 || projects.length != 1) return null;
    final task = tasks.single, project = projects.single;
    return CoachProposal(
      'Move “${text(task, 'title')}” to project “${text(project, 'name')}”',
      'PATCH',
      '/tasks/${text(task, 'id')}',
      {'project_id': project['id'], 'expected_updated_at': task['updated_at']},
    );
  }

  final taskDelete = RegExp(
    r'^(?:delete|remove)\s+(?:the\s+)?(?:task\s+)?(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (taskDelete != null && !command.contains('project')) {
    final tasks = _matches(taskDelete[1]!, data.active, 'title');
    if (tasks.length != 1) return null;
    final task = tasks.single;
    return CoachProposal(
      'Move task “${text(task, 'title')}” to Recovery',
      'DELETE',
      '/tasks/${text(task, 'id')}',
      {'confirmed': true, 'expected_updated_at': task['updated_at']},
    );
  }

  final rename = RegExp(
    r'^(?:rename|change the name of)\s+(?:the\s+)?(?:task\s+)?(.+?)\s+to\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (rename != null) {
    final tasks = _matches(rename[1]!, data.active, 'title');
    final title = _clean(rename[2]!);
    if (tasks.length != 1 || title.isEmpty || title.length > 160) return null;
    final task = tasks.single;
    return CoachProposal(
      'Rename task “${text(task, 'title')}”',
      'PATCH',
      '/tasks/${text(task, 'id')}',
      {'title': title, 'expected_updated_at': task['updated_at']},
    );
  }

  final taskNote = RegExp(
    r'^(?:update|add|set)\s+(?:task\s+)?(.+?)\s+(?:note|progress)\s+(?:to\s+|with\s+)?(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (taskNote != null) {
    final tasks = _matches(taskNote[1]!, data.active, 'title');
    final notes = _clean(taskNote[2]!);
    if (tasks.length != 1 || notes.length > 4000) return null;
    final task = tasks.single;
    return CoachProposal(
      'Update notes for “${text(task, 'title')}”',
      'PATCH',
      '/tasks/${text(task, 'id')}',
      {'notes': notes, 'expected_updated_at': task['updated_at']},
    );
  }

  final priority = RegExp(
    r'^(?:set|make|change)\s+(?:task\s+)?(.+?)\s+(?:to\s+)?(?:priority\s+|as\s+)?(high|normal|low)(?:\s+priority)?$',
    caseSensitive: false,
  ).firstMatch(input);
  if (priority != null) {
    final tasks = _matches(priority[1]!, data.active, 'title');
    if (tasks.length != 1) return null;
    final task = tasks.single;
    return CoachProposal(
      'Set “${text(task, 'title')}” to ${priority[2]} priority',
      'PATCH',
      '/tasks/${text(task, 'id')}',
      {
        'priority': priority[2]!.toLowerCase(),
        'expected_updated_at': task['updated_at'],
      },
    );
  }

  final due = RegExp(
    r'^(?:schedule|reschedule)\s+(?:task\s+)?(.+?)\s+(?:for|to|on)\s+((?:today|tomorrow|\d{4}-\d{2}-\d{2})(?:\s+(?:at\s+)?\d{1,2}(?::\d{2})?\s*(?:am|pm)?)?)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (due != null) {
    final tasks = _matches(due[1]!, data.active, 'title');
    final dueAt = coachDate(due[2]!);
    if (tasks.length != 1 || dueAt == null) return null;
    final task = tasks.single;
    final startsAt = DateTime.tryParse(text(task, 'starts_at'));
    if (startsAt != null && startsAt.isAfter(DateTime.parse(dueAt))) {
      return null;
    }
    return CoachProposal(
      'Reschedule “${text(task, 'title')}”',
      'PATCH',
      '/tasks/${text(task, 'id')}',
      {'due_at': dueAt, 'expected_updated_at': task['updated_at']},
    );
  }

  final status = RegExp(
    r'^(start|begin|initiate|complete|finish|reopen)\s+(?:task\s+)?(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  final markStatus = RegExp(
    r'^mark\s+(?:task\s+)?(.+?)\s+(?:as\s+)?(done|complete|completed|in progress|pending)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (status != null || markStatus != null) {
    final name = status != null ? status[2]! : markStatus![1]!;
    final verb = status != null ? status[1]!.toLowerCase() : 'mark';
    final explicitStatus = markStatus?[2]?.toLowerCase();
    final tasks = _matches(name, data.active, 'title');
    if (tasks.length != 1) return null;
    final task = tasks.single;
    final nextStatus =
        verb == 'start' ||
            verb == 'begin' ||
            verb == 'initiate' ||
            explicitStatus == 'in progress'
        ? 'progress'
        : verb == 'reopen' || explicitStatus == 'pending'
        ? 'pending'
        : 'done';
    if (text(task, 'status') == nextStatus) return null;
    return CoachProposal(
      '${nextStatus == 'done'
          ? 'Complete'
          : nextStatus == 'progress'
          ? 'Start'
          : 'Reopen'} “${text(task, 'title')}”',
      'PATCH',
      '/tasks/${text(task, 'id')}',
      {
        'status': nextStatus,
        'expected_updated_at': task['updated_at'],
        'confirmed': true,
      },
    );
  }
  return null;
}

String coachReply(String phrase, TrackerState data, {DateTime? now}) {
  final input = _clean(phrase);
  final lower = input.toLowerCase();
  if (input.isEmpty) return 'I’m listening. What would you like help with?';
  if (RegExp(r'^(?:do not|don.t|never|cancel|stop)\b').hasMatch(lower)) {
    return 'Of course. Nothing was changed. What shall we do instead?';
  }
  if (RegExp(r'^(?:hi|hello|hey|good morning|good evening)$').hasMatch(lower)) {
    final preferred = text(data.coachProfile, 'name');
    return 'Hello${preferred.isEmpty ? '' : ', $preferred'}! We can plan your '
        'day, review a task, or talk through what is getting in the way.';
  }
  if (RegExp(r'^(?:help|what can you do|how do i use this)$').hasMatch(lower)) {
    return 'I can review your tasks and projects, plan a deadline, update a '
        'named task, remember a coaching note, and help you choose one small '
        'next step. Every change needs your confirmation. No AI API key is used.';
  }
  if (RegExp(r'^(?:what do you remember|what is my name)$').hasMatch(lower)) {
    final preferred = text(data.coachProfile, 'name');
    final notes = text(data.coachProfile, 'notes');
    return '${preferred.isEmpty ? 'No preferred name saved.' : 'You asked me to call you $preferred.'} '
        '${notes.isEmpty ? 'No coaching notes saved.' : 'Saved note: $notes'}';
  }
  if (RegExp(
    r'^(?:list|show|read)(?: my| all| the)?\s+projects?$',
  ).hasMatch(lower)) {
    return data.projects.isEmpty
        ? 'There are no projects yet. You can say “create project …”.'
        : 'Projects: ${data.projects.map((project) => text(project, 'name')).take(20).join(', ')}.';
  }
  if (RegExp(
    r'^(?:list|show|read)(?: my| all| the)?\s+(?:(pending|open|completed|done|overdue|in progress)\s+)?tasks?$',
  ).hasMatch(lower)) {
    final mode = RegExp(
      r'^(?:list|show|read)(?: my| all| the)?\s+(pending|open|completed|done|overdue|in progress)\s+tasks?$',
    ).firstMatch(lower)?.group(1);
    final rows = data.active.where((task) {
      final status = text(task, 'status');
      if (mode == 'completed' || mode == 'done') return status == 'done';
      if (mode == 'in progress') return status == 'progress';
      if (mode == 'overdue') {
        final due = DateTime.tryParse('${text(task, 'due_at')}:00+05:30');
        return status != 'done' &&
            due != null &&
            due.isBefore(now ?? DateTime.now());
      }
      if (mode == 'pending' || mode == 'open') return status != 'done';
      return true;
    }).toList();
    return rows.isEmpty
        ? 'No matching tasks.'
        : rows
              .take(20)
              .map((task) {
                final due = text(task, 'due_at');
                return '• ${text(task, 'title')} · ${text(task, 'status')}${due.isEmpty ? '' : ' · due ${due.replaceFirst('T', ' ')}'}';
              })
              .join('\n');
  }
  if (RegExp(r'^(?:status|how am i doing|show my progress)$').hasMatch(lower)) {
    final active = data.active;
    final done = active.where((task) => task['status'] == 'done').length;
    final open = active.length - done;
    final overdue = active.where((task) {
      final due = DateTime.tryParse('${text(task, 'due_at')}:00+05:30');
      return task['status'] != 'done' &&
          due != null &&
          due.isBefore(now ?? DateTime.now());
    }).length;
    return 'You have completed $done tasks, $open still open, and $overdue overdue. '
        '${open == 0 ? 'Enjoy a breather or plan one useful thing.' : 'Choose one small next step.'}';
  }
  if (RegExp(
    r'^(?:what should i do|what is next|plan my day|what should i focus on)(?: today| now)?$',
  ).hasMatch(lower)) {
    final tasks = data.active.where((task) => task['status'] != 'done').toList()
      ..sort((a, b) {
        final priority =
            (text(b, 'priority') == 'high' ? 1 : 0) -
            (text(a, 'priority') == 'high' ? 1 : 0);
        if (priority != 0) return priority;
        return text(a, 'due_at', '9999').compareTo(text(b, 'due_at', '9999'));
      });
    return tasks.isEmpty
        ? 'There are no open tasks. Enjoy the breathing room or add one useful task.'
        : 'Start with “${text(tasks.first, 'title')}”${text(tasks.first, 'due_at').isEmpty ? '' : ' (due ${text(tasks.first, 'due_at').replaceFirst('T', ' ')})'}. Ten minutes of real progress is enough to begin.';
  }
  if (RegExp(
    r'^(?:motivate me|encourage me|i need motivation)$',
  ).hasMatch(lower)) {
    final tone = text(data.coachPreferences, 'tone', 'friendly');
    return tone == 'strict'
        ? 'Choose one task, reduce it to a first step, and start now.'
        : tone == 'sarcastic'
        ? 'The task will not finish itself. Give it ten focused minutes.'
        : tone == 'humble'
        ? 'A difficult day does not erase your effort. Start where you are.'
        : 'Small steps count. One focused task is enough to build momentum.';
  }
  if (RegExp(
    r'\b(stressed|sad|overwhelmed|exhausted|anxious|rough day|feel bad)\b',
  ).hasMatch(lower)) {
    return 'I’m sorry this feels heavy. You do not have to solve the whole day '
        'right now. Take a breath; would it help to talk it through or choose '
        'one very small task?';
  }
  final vagueTask = RegExp(
    r'^(?:create|add|make|new|schedule)\s+(?:a\s+)?task(?:\s+(?:called|named))?\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(input);
  if (vagueTask != null) {
    final candidates = _matches(vagueTask[1]!, data.active, 'title');
    if (candidates.isNotEmpty) {
      return 'That task text matches existing items: ${candidates.take(5).map((task) => text(task, 'title')).join(', ')}. Add a different task title or use an exact task command.';
    }
  }
  return 'I did not find one clear request. Try “list tasks”, “create task '
      'Read due tomorrow at 8 pm”, “complete task Read”, “reschedule task Read '
      'for Friday”, or “search web for a public topic”. I never change a task '
      'without confirmation.';
}

bool _isPersonalSearch(String value) => RegExp(
  r'\b(?:my|our|me|mine|your|you)\b',
  caseSensitive: false,
).hasMatch(value);

class _CoachMessage {
  final String speaker, text;
  const _CoachMessage(this.speaker, this.text);
}

class TypedCoach extends StatefulWidget {
  final TrackerState data;
  final bool busy;
  final bool initialVoice;
  final Future<bool> Function(String, String, [Json?]) update;
  final Future<bool> Function(String, String) confirm;
  final Future<Json> Function(String, String, [Json?]) request;
  const TypedCoach({
    super.key,
    required this.data,
    required this.busy,
    required this.update,
    required this.confirm,
    required this.request,
    this.initialVoice = false,
  });

  @override
  State<TypedCoach> createState() => _TypedCoachState();
}

class _TypedCoachState extends State<TypedCoach> {
  final _controller = TextEditingController();
  final _speech = stt.SpeechToText();
  final _tts = FlutterTts();
  final List<_CoachMessage> _messages = [];
  late TrackerState _data;
  bool _sending = false;
  bool _listening = false;
  bool _voiceConversation = false;
  bool _speechReady = false;
  String? _voiceStatus;

  @override
  void initState() {
    super.initState();
    _data = widget.data;
    _messages.add(
      const _CoachMessage(
        'Coach',
        'Hello! I can help review your tasks, plan a small next step, or '
            'make a change after you confirm it.',
      ),
    );
    if (widget.initialVoice) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_setVoiceConversation(true));
      });
    }
  }

  @override
  void didUpdateWidget(covariant TypedCoach oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) _data = widget.data;
  }

  @override
  void dispose() {
    unawaited(_speech.stop());
    unawaited(_tts.stop());
    _controller.dispose();
    super.dispose();
  }

  Future<void> _setVoiceConversation(bool enabled) async {
    if (!enabled) {
      setState(() {
        _voiceConversation = false;
        _listening = false;
        _voiceStatus = 'Voice conversation stopped.';
      });
      await _speech.stop();
      await _tts.stop();
      return;
    }
    setState(() {
      _voiceConversation = true;
      _voiceStatus = 'Requesting voice recognition…';
    });
    await _listen();
  }

  Future<void> _listen() async {
    if (_listening || _sending) return;
    try {
      if (!_speechReady) {
        _speechReady = await _speech.initialize(
          onStatus: (status) {
            if (!mounted) return;
            if (status == 'notListening' && _listening) {
              setState(() => _listening = false);
            }
          },
          onError: (error) {
            if (mounted) {
              setState(() {
                _listening = false;
                _voiceStatus =
                    'Speech recognition unavailable: ${error.errorMsg}. You can type instead.';
              });
            }
          },
        );
      }
      if (!_speechReady) {
        setState(() {
          _voiceConversation = false;
          _voiceStatus =
              'Speech recognition is unavailable. You can type instead.';
        });
        return;
      }
      setState(() {
        _listening = true;
        _voiceStatus = 'Listening…';
      });
      await _speech.listen(
        listenOptions: stt.SpeechListenOptions(
          localeId: 'en-IN',
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(seconds: 3),
        ),
        onResult: (result) {
          if (!mounted || !result.finalResult) return;
          final transcript = result.recognizedWords.trim();
          setState(() {
            _listening = false;
            _controller.text = transcript;
            _controller.selection = TextSelection.collapsed(
              offset: _controller.text.length,
            );
            _voiceStatus = transcript.isEmpty
                ? 'No speech recognized. Try again or type.'
                : 'Transcript ready. Review it before sending.';
          });
          unawaited(_speech.stop());
          if (_voiceConversation && transcript.isNotEmpty) {
            unawaited(send());
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _listening = false;
          _voiceConversation = false;
          _voiceStatus = 'Could not start speech recognition: $e';
        });
      }
    }
  }

  Future<void> _speak(String value) async {
    try {
      await _tts.setLanguage('en-IN');
      await _tts.setSpeechRate(.96);
      await _tts.awaitSpeakCompletion(true);
      await _tts.speak(value);
    } catch (e) {
      if (mounted) {
        setState(() {
          _voiceConversation = false;
          _voiceStatus = 'Voice output unavailable: $e';
        });
      }
    }
    if (_voiceConversation && mounted) await _listen();
  }

  Future<String> _searchPublic(String query) async {
    if (_isPersonalSearch(query)) {
      return 'That sounds personal, so I will not send it to public search. '
          'Ask about a general topic without private details.';
    }
    if (query.isEmpty) {
      return 'Add a public search topic after “search web for”.';
    }
    if (!await widget.confirm(
      'Search public sources?',
      'Only this public topic will be sent; task and account data are not included:\n$query',
    )) {
      return 'Search canceled.';
    }
    final mode =
        RegExp(
          r'\b(latest|current|news|recent)\b',
          caseSensitive: false,
        ).hasMatch(query)
        ? 'news'
        : RegExp(
            r'\b(research|study|studies|paper|evidence)\b',
            caseSensitive: false,
          ).hasMatch(query)
        ? 'research'
        : 'general';
    final result = await widget.request('POST', '/research', {
      'query': query,
      'mode': mode,
      'public_query': true,
    });
    final sources = result['sources'] as List? ?? [];
    if (sources.isEmpty) {
      return 'No verified sources were returned. Try another topic.';
    }
    return sources
        .take(5)
        .map((source) {
          final row = source as Map;
          return '${row['title'] ?? 'Source'}\n${row['url'] ?? ''}';
        })
        .join('\n\n');
  }

  Future<void> send() async {
    if (_sending || widget.busy) return;
    final input = _controller.text.trim();
    if (input.isEmpty) return;
    _controller.clear();
    setState(() {
      _sending = true;
      _messages.add(_CoachMessage('You', input));
    });
    var reply = '';
    try {
      final search = RegExp(
        r'^(?:search(?: the)? web for|search for|look up|research)\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(input);
      if (search != null) {
        reply = await _searchPublic(_clean(search[1]!));
        return;
      }
      final proposal = proposeCoach(input, _data);
      if (proposal != null) {
        if (await widget.confirm(
          'Confirm coach action',
          proposal.description,
        )) {
          final ok = await widget.update(
            proposal.method,
            proposal.path,
            proposal.body,
          );
          if (ok) {
            _data = TrackerState(await widget.request('GET', '/state'));
            reply = 'Saved. ${proposal.description} is complete.';
          } else {
            reply =
                'Could not save that change. Refresh and check the task before retrying.';
          }
        } else {
          reply = 'No change made.';
        }
      } else {
        reply = coachReply(input, _data);
        final ambiguous = RegExp(
          r'^(?:complete|finish|start|begin|reopen|remove|delete|restore|reschedule|schedule)\s+(?:task\s+)?(.+)$',
          caseSensitive: false,
        ).firstMatch(input);
        if (ambiguous != null) {
          final matches = [
            ..._matches(ambiguous[1]!, _data.active, 'title'),
            ..._matches(ambiguous[1]!, _data.recovery, 'title'),
          ];
          if (matches.length > 1) {
            reply =
                'Several tasks match. Use an exact title: '
                '${matches.take(5).map((task) => text(task, 'title')).join(', ')}.';
          } else if (matches.length == 1) {
            reply =
                'I found “${text(matches.single, 'title')}”, but I could not '
                'safely determine the requested change. Try “complete task '
                '${text(matches.single, 'title')}” or “reschedule task '
                '${text(matches.single, 'title')} for tomorrow at 8 pm”.';
          }
        }
      }
    } catch (e) {
      reply = e is ApiException
          ? e.message
          : 'Could not complete the request: $e';
    } finally {
      if (mounted) {
        if (reply.isNotEmpty) _messages.add(_CoachMessage('Coach', reply));
        setState(() {
          _sending = false;
          if (_messages.length > 40) _messages.removeAt(0);
        });
        if (reply.isNotEmpty && _voiceConversation) await _speak(reply);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Coach conversation · local, no AI key',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                tooltip: _listening ? 'Stop listening' : 'Speak a message',
                onPressed: _sending
                    ? null
                    : () async {
                        if (_listening) {
                          await _speech.stop();
                          setState(() {
                            _listening = false;
                            _voiceStatus = 'Listening stopped.';
                          });
                        } else {
                          await _listen();
                        }
                      },
                icon: Icon(_listening ? Icons.mic : Icons.mic_none),
              ),
              IconButton(
                tooltip: 'Speak the last coach response',
                onPressed: _messages.isEmpty
                    ? null
                    : () => _speak(
                        _messages
                            .lastWhere(
                              (message) => message.speaker == 'Coach',
                              orElse: () => const _CoachMessage('Coach', ''),
                            )
                            .text,
                      ),
                icon: const Icon(Icons.volume_up_outlined),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _voiceConversation,
            onChanged: _sending
                ? null
                : (enabled) => _setVoiceConversation(enabled),
            title: const Text('Voice conversation'),
            subtitle: const Text(
              'Speech recognition and device text-to-speech. Review and confirm every change.',
            ),
          ),
          if (_voiceStatus != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_voiceStatus!, style: const TextStyle(color: ice)),
            ),
          for (final message in _messages.take(20))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: SelectableText('${message.speaker}: ${message.text}'),
            ),
          TextField(
            controller: _controller,
            onSubmitted: (_) => send(),
            maxLength: 1000,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: 'Message coach',
              suffixIcon: IconButton(
                onPressed: _sending || widget.busy ? null : send,
                icon: const Icon(Icons.send),
              ),
            ),
          ),
          if (_sending) const LinearProgressIndicator(),
          const Text(
            'Voice is processed by the device speech service. The coach uses '
            'local rules; public search is separate and always asks first.',
            style: TextStyle(fontSize: 12, color: ice),
          ),
        ],
      ),
    ),
  );
}
