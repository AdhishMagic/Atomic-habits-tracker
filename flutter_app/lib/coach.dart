import 'dart:async';
import 'dart:io' show Platform;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:speech_to_text/speech_recognition_error.dart';

import 'api.dart';
import 'callback_logic.dart';
import 'call_speech.dart';
import 'chat_intents.dart';
import 'emotional_coach.dart';
import 'expanded_intents.dart';
import 'models.dart';
import 'visuals.dart';

export 'callback_logic.dart'
    show wantsCallback, parseCallbackDelay, callbackLabel;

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
    RegExp(
      r'^(?:please|could you|can you|would you|i need to|i want to|can we|let.s)\s+',
      caseSensitive: false,
    ),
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

String dayPlan(TrackerState data, {DateTime? now}) {
  final today = istDay(now ?? DateTime.now());
  final open = data.active.where((t) => t['status'] != 'done').toList();
  if (open.isEmpty) {
    return 'Your task list is clear. What’s one thing you want to finish today? I can help you add it after you confirm.';
  }
  bool dueToday(Json t) {
    final due = text(t, 'due_at'), start = text(t, 'starts_at');
    return (due.length >= 10 && due.substring(0, 10).compareTo(today) <= 0) ||
        start.startsWith(today);
  }

  final todayTasks = open.where(dueToday).toList();
  final rows = todayTasks.isNotEmpty ? todayTasks : open;
  rows.sort((a, b) {
    final high =
        (b['priority'] == 'high' ? 1 : 0) - (a['priority'] == 'high' ? 1 : 0);
    if (high != 0) return high;
    final da = text(a, 'due_at'), db = text(b, 'due_at');
    return (da.isEmpty ? '9999' : da).compareTo(db.isEmpty ? '9999' : db);
  });
  final lines = <String>[
    todayTasks.isNotEmpty
        ? 'Here’s a realistic plan for today:'
        : 'Nothing is due today. Here are your next open tasks:',
  ];
  var i = 1;
  for (final task in rows.take(3)) {
    final due = text(task, 'due_at');
    final label = due.startsWith(today) && due.length >= 16
        ? ' · due ${due.substring(11, 16)} IST'
        : due.isEmpty
        ? ''
        : ' · due ${due.replaceFirst('T', ' ')}';
    lines.add('${i++}. ${text(task, 'title')}$label');
  }
  lines.add(
    'Start with the first one. Want help breaking it into a smaller step?',
  );
  return lines.join('\n');
}

String coachReply(String phrase, TrackerState data, {DateTime? now}) {
  final input = _clean(phrase);
  final lower = input.toLowerCase();
  if (expandedIntent(input) == 'plan_day') return dayPlan(data, now: now);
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
  final feeling = classifyFeeling(input);
  if (feeling != null && feeling != CoachFeeling.neutral) {
    return EmotionalCoach().conversationReply(input, feeling)!;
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
  return 'I’m not sure I understood that yet. Could you tell me a little more?';
}

bool _isPersonalSearch(String value) => RegExp(
  r'\b(?:my|our|me|mine|your|you)\b',
  caseSensitive: false,
).hasMatch(value);

class CoachMessage {
  final String speaker, text;
  const CoachMessage(this.speaker, this.text);
}

class TypedCoach extends StatefulWidget {
  final TrackerState data;
  final bool busy;
  final bool initialVoice;
  final List<CoachMessage>? history;
  final Future<void> Function()? onCall, onSettings, onCallbackScheduled;
  final Future<DateTime> Function(Duration)? onSnooze;
  final String? taskId;
  final bool callMode, active;
  final bool?
  nativeCallSpeech; // test override; Android calls use it by default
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
    this.history,
    this.onCall,
    this.onSettings,
    this.onSnooze,
    this.onCallbackScheduled,
    this.taskId,
    this.callMode = false,
    this.active = true,
    this.nativeCallSpeech,
  });

  @override
  State<TypedCoach> createState() => _TypedCoachState();
}

class _TypedCoachState extends State<TypedCoach> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _speech = stt.SpeechToText();
  final _callSpeech = CallSpeech();
  final _tts = FlutterTts();
  late final List<CoachMessage> _messages;
  CoachProposal? _pending;
  String? _checkStage;
  bool _awaitingCallbackTime = false;
  bool _offeredPlan = false;
  bool _speaking = false;
  bool _voiceConfigured = false;
  int _audioEpoch = 0;
  late final EmotionalCoach _emotion;
  bool _disposed = false;
  late TrackerState _data;
  bool _sending = false;
  bool _listening = false;
  bool _voiceConversation = false;
  bool _speechReady = false, _initializingSpeech = false, _startingMic = false;
  bool _foreground = true, _greetingPending = false, _oneShot = false;
  bool _systemSpeechLocale = false;
  int _silentRetries = 0;
  int _nativeFailures = 0, _pluginFailures = 0;
  bool _nativeFailed = false,
      _nativePermissionReady = false,
      _usingNativeTurn = false;
  bool get _preferNative =>
      widget.callMode &&
      (widget.nativeCallSpeech ?? Platform.isAndroid) &&
      !_nativeFailed;
  Timer? _voiceTimer;
  static _TypedCoachState? _audioOwner;
  late String _greeting;
  String? _voiceStatus;
  bool get _canAudio => mounted && !_disposed && widget.active && _foreground;
  bool get _wantsMic => _voiceConversation || _oneShot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _data = widget.data;
    _messages = widget.history ?? [];
    final today = _data.checkins
        .where((c) => c['day'] == istDay(DateTime.now()))
        .firstOrNull;
    _emotion = EmotionalCoach(mood: text(today ?? {}, 'mood', 'okay'));
    // Reconstruct recent session tone when moving between chat and calls.
    for (final message
        in _messages
            .where((m) => m.speaker == 'You')
            .toList()
            .reversed
            .take(8)
            .toList()
            .reversed) {
      _emotion.observe(message.text);
      _emotion.paceRequest(message.text);
    }
    if (_messages.isNotEmpty && _messages.last.speaker == 'Coach') {
      _emotion.rememberReply(_messages.last.text);
    }
    final task = _callTask;
    final greeting = widget.callMode
        ? task == null
              ? 'Hey! Good to hear from you. How’s your day going?'
              : _emotion.checkInGreeting(text(task, 'title'))
        : 'Hey! How’s your day going? We can talk or plan your next step.';
    if (task != null) _checkStage = 'status';
    if (_messages.isEmpty || widget.callMode) {
      _messages.add(CoachMessage('Coach', greeting));
    }
    _greeting = greeting;
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _voiceConversation = widget.initialVoice;
    _greetingPending = widget.initialVoice;
    if (widget.initialVoice) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _queueVoice(const Duration(milliseconds: 300));
      });
    }
  }

  Json? get _callTask {
    if (widget.taskId == null) return null;
    for (final task in _data.active) {
      if (task['id'] == widget.taskId && task['status'] != 'done') return task;
    }
    return null;
  }

  CoachProposal taskCheckIn(Json task, String outcome, {String reason = ''}) =>
      CoachProposal(
        outcome == 'done'
            ? 'Mark “${text(task, 'title')}” done'
            : 'Record why “${text(task, 'title')}” is unfinished: $reason',
        'POST',
        '/tasks/${task['id']}/checkin',
        {
          'outcome': outcome,
          'expected_updated_at': task['updated_at'],
          'confirmed': true,
          if (outcome == 'not_done') 'reason': reason,
        },
      );

  @override
  void didUpdateWidget(covariant TypedCoach oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) _data = widget.data;
    if (!widget.active && oldWidget.active) {
      _suspendVoice();
    } else if (widget.active && !oldWidget.active && _wantsMic) {
      _queueVoice(const Duration(milliseconds: 300));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _voiceConversation = false;
    _oneShot = false;
    _voiceTimer?.cancel();
    unawaited(_stopAudio());
    _controller.dispose();
    super.dispose();
  }

  // Never let a disposed/covered chat stop the active call's shared engine.
  Future<void> _stopAudio() async {
    _audioEpoch++;
    _voiceTimer?.cancel();
    _speaking = false;
    _listening = false;
    _startingMic = false;
    if (_audioOwner != this) return;
    await _callSpeech.stop();
    _usingNativeTurn = false;
    if (_speech.isListening) {
      try {
        await _speech.cancel();
      } catch (_) {}
    }
    if (_audioOwner == this) {
      try {
        await _tts.stop();
      } catch (_) {}
      if (_audioOwner == this) _audioOwner = null;
    }
  }

  void _suspendVoice() {
    _voiceTimer?.cancel();
    _listening = false;
    _startingMic = false;
    // Android's runtime permission prompt temporarily makes the Activity
    // inactive. Do not discard the permission Future or the user's opt-in.
    if (!_initializingSpeech) unawaited(_stopAudio());
    if (mounted && _wantsMic) {
      setState(
        () => _voiceStatus = 'Microphone paused while the app is not active.',
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      if (_wantsMic || _listening || _speaking || _startingMic) _suspendVoice();
    } else if (_wantsMic) {
      _queueVoice(const Duration(milliseconds: 300));
    }
  }

  void _queueVoice([Duration delay = const Duration(milliseconds: 350)]) {
    _voiceTimer?.cancel();
    if (!_canAudio || !_wantsMic) return;
    _voiceTimer = Timer(delay, () async {
      if (!_canAudio ||
          !_wantsMic ||
          _sending ||
          _speaking ||
          _initializingSpeech ||
          _startingMic ||
          _listening) {
        return;
      }
      if (_greetingPending && _voiceConversation) {
        _greetingPending = false;
        await _speak(_greeting);
      } else {
        await _listen();
      }
    });
  }

  Future<void> _setVoiceConversation(bool enabled) async {
    if (!enabled) {
      setState(() {
        _voiceConversation = false;
        _oneShot = false;
        _greetingPending = false;
        _voiceStatus = 'Microphone muted. Tap to speak again.';
      });
      await _stopAudio();
      return;
    }
    setState(() {
      _voiceConversation = widget.callMode;
      _oneShot = !widget.callMode;
      _silentRetries = 0;
      _nativeFailures = 0;
      _pluginFailures = 0;
      _nativeFailed = false;
      _voiceStatus = 'Starting microphone…';
    });
    await _listen();
  }

  void _speechStatus(String status) {
    if (!_canAudio ||
        _audioOwner != this ||
        !_wantsMic ||
        _usingNativeTurn ||
        _speaking ||
        _sending) {
      return;
    }
    if (status == 'listening') {
      _voiceTimer?.cancel();
      setState(() {
        _startingMic = false;
        _listening = true;
        _voiceStatus = 'Listening… Speak now.';
      });
    } else if (status == 'notListening' || status == 'done') {
      setState(() {
        _startingMic = false;
        _listening = false;
      });
      // notListening may precede the final transcript. Wait for done/final.
      _retryMic(
        status == 'done'
            ? const Duration(milliseconds: 500)
            : const Duration(milliseconds: 2300),
      );
    }
  }

  void _retryMic(Duration delay) {
    _voiceTimer?.cancel();
    if (!_canAudio || !_wantsMic || _speaking || _sending) return;
    if (!_voiceConversation) {
      _voiceTimer = Timer(delay, () {
        if (!_canAudio || !_wantsMic || _sending || _speaking || _listening) {
          return;
        }
        setState(() {
          _voiceConversation = false;
          _oneShot = false;
          _voiceStatus = 'No speech detected. Tap the microphone to try again.';
        });
      });
      return;
    }
    setState(() => _voiceStatus = 'Waiting for your voice…');
    final wait = _silentRetries >= 3 && delay < const Duration(seconds: 2)
        ? const Duration(seconds: 2)
        : delay;
    _voiceTimer = Timer(wait, () {
      if (!_canAudio || !_wantsMic || _sending || _speaking) return;
      _silentRetries++;
      unawaited(_listen());
    });
  }

  void _speechError(SpeechRecognitionError error) {
    if (!_canAudio ||
        _audioOwner != this ||
        !_wantsMic ||
        _usingNativeTurn ||
        _sending ||
        _speaking) {
      return;
    }
    setState(() {
      _startingMic = false;
      _listening = false;
    });
    final code = error.errorMsg.toLowerCase();
    if ((code.contains('language_not_supported') ||
            code.contains('language_unavailable')) &&
        !_systemSpeechLocale) {
      _systemSpeechLocale = true;
      _retryMic(const Duration(milliseconds: 500));
      return;
    }
    if (widget.callMode &&
        (code.contains('client') ||
            code.contains('busy') ||
            code.contains('audio_error')) &&
        _pluginFailures < 2) {
      _pluginFailures++;
      _systemSpeechLocale = true;
      _retryMic(const Duration(milliseconds: 900));
      return;
    }
    if (code.contains('no_match') ||
        code.contains('speech_timeout') ||
        code.contains('recognizer_busy')) {
      _retryMic(const Duration(milliseconds: 750));
      return;
    }
    _voiceTimer?.cancel();
    setState(() {
      _voiceConversation = false;
      _oneShot = false;
      _voiceStatus =
          'Microphone unavailable (${error.errorMsg}). Check microphone permission and speech recognition, then tap to retry.';
    });
  }

  void _nativeError(String code) {
    if (!_canAudio ||
        _audioOwner != this ||
        !_wantsMic ||
        _sending ||
        _speaking) {
      return;
    }
    _voiceTimer?.cancel();
    _usingNativeTurn = false;
    setState(() {
      _startingMic = false;
      _listening = false;
    });
    if (code == 'error_permission') {
      _nativePermissionReady = false;
      setState(() {
        _voiceConversation = false;
        _oneShot = false;
        _voiceStatus = 'Allow microphone access, then tap to speak.';
      });
      return;
    }
    if (code.contains('no_match') || code.contains('speech_timeout')) {
      _retryMic(const Duration(milliseconds: 700));
      return;
    }
    _nativeFailures++;
    if (_nativeFailures <= 2) {
      _systemSpeechLocale = true;
      setState(() => _voiceStatus = 'Reconnecting the microphone…');
      _voiceTimer = Timer(const Duration(milliseconds: 900), () {
        if (_canAudio && _wantsMic) unawaited(_listen());
      });
      return;
    }
    // Isolated fresh Android sessions failed; use the exact proven normal
    // chat recognizer instead, keeping voice turn-taking in this call.
    _nativeFailed = true;
    _systemSpeechLocale = true;
    setState(() => _voiceStatus = 'Trying the chat microphone…');
    _queueVoice(const Duration(milliseconds: 900));
  }

  Future<void> _listenNative() async {
    _voiceTimer?.cancel();
    _audioOwner = this;
    final epoch = ++_audioEpoch;
    bool active() =>
        _canAudio && _audioOwner == this && epoch == _audioEpoch && _wantsMic;
    try {
      if (!_nativePermissionReady) {
        _initializingSpeech = true;
        setState(() => _voiceStatus = 'Checking microphone permission…');
        try {
          _nativePermissionReady = await _speech.hasPermission;
          if (!_nativePermissionReady) {
            _speechReady = await _speech.initialize(
              onStatus: _speechStatus,
              onError: _speechError,
            );
            _nativePermissionReady = _speechReady;
          }
        } finally {
          _initializingSpeech = false;
        }
        if (!mounted || _audioOwner != this) return;
        if (!_nativePermissionReady) {
          _nativeError('error_permission');
          return;
        }
      }
      if (!active()) {
        if (_canAudio && _wantsMic) _queueVoice();
        return;
      }
      // The previous recognition service is idle before the independent
      // call session opens. Avoid cancel() on an already-idle recognizer.
      if (_speech.isListening) await _speech.cancel();
      if (!active()) return;
      _usingNativeTurn = true;
      setState(() {
        _startingMic = true;
        _listening = false;
        _voiceStatus = 'Connecting call microphone…';
      });
      final started = await _callSpeech.start(
        locale: _systemSpeechLocale ? null : 'en-IN',
        onEvent: (kind, value) {
          if (!active() || _sending || _speaking) return;
          switch (kind) {
            case 'listening':
              _voiceTimer?.cancel();
              setState(() {
                _startingMic = false;
                _listening = true;
                _voiceStatus = 'Listening… Speak now.';
              });
              break;
            case 'processing':
              setState(() {
                _startingMic = true;
                _listening = false;
                _voiceStatus = 'Processing voice…';
              });
              _voiceTimer?.cancel();
              _voiceTimer = Timer(const Duration(seconds: 10), () async {
                if (!active() || !_startingMic) return;
                await _callSpeech.stop();
                if (active()) _nativeError('error_client');
              });
              break;
            case 'partial':
              final partial = value?.trim() ?? '';
              if (partial.isNotEmpty) {
                setState(
                  () => _voiceStatus =
                      'Listening… ${partial.length > 80 ? partial.substring(0, 80) : partial}',
                );
              }
              break;
            case 'final':
              _voiceTimer?.cancel();
              _usingNativeTurn = false;
              _nativeFailures = 0;
              _silentRetries = 0;
              final transcript = value?.trim() ?? '';
              setState(() {
                _startingMic = false;
                _listening = false;
                _voiceStatus = 'Voice received.';
              });
              if (transcript.isEmpty) {
                _retryMic(const Duration(milliseconds: 500));
                return;
              }
              // Speech outside a task confirmation never mutates the tracker.
              unawaited(send(transcript, true));
              break;
            case 'error':
              _nativeError(value ?? 'error_client');
              break;
          }
        },
      );
      if (!active()) return;
      if (!started) {
        _nativeError('error_client');
        return;
      }
      if (_startingMic) {
        _voiceTimer = Timer(const Duration(seconds: 6), () async {
          if (!active() || !_startingMic) return;
          await _callSpeech.stop();
          if (active()) _nativeError('error_client');
        });
      }
    } catch (e) {
      _initializingSpeech = false;
      if (active()) {
        _nativeError(e is PlatformException ? e.code : 'error_client');
      }
    }
  }

  Future<void> _listen() async {
    if (!_canAudio ||
        !_wantsMic ||
        _listening ||
        _startingMic ||
        _initializingSpeech ||
        _sending ||
        _speaking) {
      return;
    }
    if (_preferNative) {
      await _listenNative();
      return;
    }
    _usingNativeTurn = false;
    _voiceTimer?.cancel();
    _audioOwner = this;
    final epoch = ++_audioEpoch;
    bool active() =>
        _canAudio && _audioOwner == this && epoch == _audioEpoch && _wantsMic;
    try {
      if (!_speechReady) {
        _initializingSpeech = true;
        if (mounted) {
          setState(() => _voiceStatus = 'Checking microphone permission…');
        }
        try {
          _speechReady = await _speech.initialize(
            onStatus: _speechStatus,
            onError: _speechError,
          );
        } finally {
          _initializingSpeech = false;
        }
        if (!mounted || _audioOwner != this) return;
        if (!_speechReady) {
          setState(() {
            _voiceConversation = false;
            _oneShot = false;
            _voiceStatus =
                'Speech recognition not available. Allow microphone access in Android Settings and enable a speech recognition service, then tap to retry.';
          });
          return;
        }
      }
      // speech_to_text is a singleton; initialize() returns early once ready
      // and DOES NOT replace old widget callbacks. Always rebind this owner.
      if (!active()) {
        if (_canAudio && _wantsMic) _queueVoice();
        return;
      }
      _speech.statusListener = _speechStatus;
      _speech.errorListener = _speechError;
      setState(() {
        _startingMic = true;
        _listening = false;
        _voiceStatus = 'Starting microphone…';
      });
      await _speech.listen(
        listenOptions: stt.SpeechListenOptions(
          localeId: _systemSpeechLocale ? null : 'en-IN',
          listenFor: const Duration(seconds: 30),
          pauseFor: _emotion.style.listenPause,
          partialResults: true,
          cancelOnError: true,
        ),
        onResult: (result) {
          if (!active() || _sending || _speaking) return;
          final transcript = result.recognizedWords.trim();
          if (!result.finalResult) {
            if (transcript.isNotEmpty) {
              setState(
                () => _voiceStatus =
                    'Listening… ${transcript.length > 80 ? transcript.substring(0, 80) : transcript}',
              );
            }
            return;
          }
          _voiceTimer?.cancel();
          _startingMic = false;
          _listening = false;
          _silentRetries = 0;
          _pluginFailures = 0;
          if (transcript.isEmpty) {
            _retryMic(const Duration(milliseconds: 500));
            return;
          }
          setState(() {
            _controller.text = transcript;
            _controller.selection = TextSelection.collapsed(
              offset: transcript.length,
            );
            _voiceStatus = 'Voice received.';
          });
          if (_voiceConversation) {
            unawaited(send(transcript, true));
          } else {
            _oneShot = false;
            setState(() => _voiceStatus = 'Voice received. Review and send.');
          }
        },
      );
      if (!active()) return;
      if (_startingMic && !_listening) {
        _voiceTimer = Timer(const Duration(seconds: 4), () {
          if (!active() || !_startingMic) return;
          setState(() => _startingMic = false);
          _retryMic(const Duration(milliseconds: 500));
        });
      }
    } catch (e) {
      if (mounted && _audioOwner == this) {
        _initializingSpeech = false;
        setState(() {
          _startingMic = false;
          _listening = false;
          _voiceConversation = false;
          _oneShot = false;
          _voiceStatus = 'Could not start microphone: $e. Tap to retry.';
        });
      }
    }
  }

  Future<void> _speak(String value) async {
    if (!_canAudio || _speaking || value.isEmpty) return;
    _voiceTimer?.cancel();
    _audioOwner = this;
    final epoch = ++_audioEpoch;
    bool active() => _canAudio && _audioOwner == this && epoch == _audioEpoch;
    final style = _emotion.style;
    setState(() {
      _speaking = true;
      _startingMic = false;
      _listening = false;
      _voiceStatus = 'Coach speaking…';
    });
    try {
      await _callSpeech.stop();
      _usingNativeTurn = false;
      if (_speech.isListening) await _speech.cancel();
      if (!active()) return;
      if (!_voiceConfigured) {
        await _tts.setLanguage('en-IN');
        if (!active()) return;
        // Choose a good installed voice only. Do not switch to a network-only
        // voice or require a new speech service.
        try {
          final voice = preferLocalVoice(
            await _tts.getVoices.timeout(const Duration(seconds: 2)),
          );
          if (!active()) return;
          if (voice != null) await _tts.setVoice(voice);
        } catch (_) {}
        if (!active()) return;
        _voiceConfigured = true;
      }
      // Native Android doubles this value; .49 is a normal conversational rate,
      // unlike the previous .96 which sounded nearly twice as fast.
      if (!active()) return;
      await _tts.setSpeechRate(style.rate);
      if (!active()) return;
      try {
        await _tts.setPitch(style.pitch);
      } catch (_) {}
      if (!active()) return;
      await _tts.awaitSpeakCompletion(true);
      final spoken = value.replaceAll(RegExp(r'https?://\S+'), '').trim();
      final chunks = speechChunks(spoken);
      for (var i = 0; i < chunks.length; i++) {
        if (!active()) return;
        await _tts.speak(chunks[i]).timeout(const Duration(seconds: 35));
        if (i + 1 < chunks.length && active()) {
          await Future<void>.delayed(style.pause);
        }
      }
    } catch (e) {
      if (active()) {
        try {
          await _tts.stop().timeout(const Duration(seconds: 2));
        } catch (_) {}
        if (!active()) return;
        setState(() {
          _voiceStatus =
              'Voice output unavailable. You can still speak or type.';
          _speaking = false;
        });
      }
    } finally {
      if (active()) {
        setState(() => _speaking = false);
      }
    }
    if (active() && _voiceConversation) {
      _queueVoice(
        widget.callMode ? const Duration(milliseconds: 850) : style.pause,
      );
    }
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
        .take(3)
        .map((source) {
          final row = source as Map;
          final snippet = (row['snippet'] ?? '').toString().trim();
          final summary = snippet.length > 360
              ? '${snippet.substring(0, 360)}…'
              : snippet;
          return [
            (row['title'] ?? 'Source').toString(),
            if (summary.isNotEmpty) summary,
            if (row['source'] != null) 'Source: ${row['source']}',
            if (row['url'] != null) row['url'].toString(),
          ].join('\n');
        })
        .join('\n\n');
  }

  Future<void> send([String? quick, bool fromVoice = false]) async {
    if (_sending || widget.busy || !widget.active) return;
    final input = (quick ?? _controller.text).trim();
    if (input.isEmpty) return;
    final wasListening = _listening;
    _controller.clear();
    _voiceTimer?.cancel();
    setState(() {
      _sending = true;
      _startingMic = false;
      _listening = false;
      _messages.add(CoachMessage('You', input));
    });
    var reply = '';
    var callbackScheduled = false;
    final wasListeningOnly = _emotion.listeningOnly;
    final feeling = _emotion.observe(input);
    final intent = expandedIntent(input);
    const socialLabels = {
      'hearing',
      'presence',
      'identity',
      'greeting',
      'wellbeing',
      'thanks',
      'goodbye',
      'capabilities',
      'bored',
      'joke',
      'chat',
      'time',
      'date',
    };
    final socialIntent =
        chatIntent(input) ?? (socialLabels.contains(intent) ? intent : null);
    try {
      if (_audioOwner == this) {
        _audioEpoch++;
        if (_speaking) {
          _speaking = false;
          try {
            await _tts.stop().timeout(const Duration(seconds: 2));
          } catch (_) {}
        }
        if (!fromVoice) {
          await _callSpeech.stop();
          _usingNativeTurn = false;
          if (_speech.isListening) {
            try {
              await _speech.cancel().timeout(const Duration(seconds: 2));
            } catch (_) {}
          }
        }
      }
      if (!mounted) return;
      if (explicitSafetyConcern(input)) {
        _pending = null;
        _checkStage = null;
        _awaitingCallbackTime = false;
        reply = safetyReply;
        return;
      }
      if (socialIntent == 'hearing' ||
          socialIntent == 'presence' ||
          socialIntent == 'identity') {
        reply = simpleChatReply(
          socialIntent!,
          name: _data.coachName,
          fromVoice: fromVoice,
          callMode: widget.callMode,
          micEnabled: _voiceConversation || _oneShot,
          micListening: wasListening,
          now: istNow(DateTime.now()),
        );
        return;
      }
      final pace = _emotion.paceRequest(input);
      if (pace != null) {
        reply =
            pace +
            (_pending == null
                ? ''
                : ' Your proposed change is still waiting for confirmation.');
        return;
      }
      if (_emotion.wantsConversation(input)) {
        final pending =
            _pending != null || _checkStage != null || _awaitingCallbackTime;
        _pending = null;
        _checkStage = null;
        _awaitingCallbackTime = false;
        reply = _emotion.conversationReply(input, feeling)!;
        if (pending) reply += ' No task changes were made.';
        return;
      }
      if (widget.callMode && (wantsCallback(input) || _awaitingCallbackTime)) {
        final delay = parseCallbackDelay(
          wantsCallback(input) ? input : 'call me after $input',
        );
        if (delay == null) {
          if (RegExp(
            r'^(?:cancel|no|stop)$',
            caseSensitive: false,
          ).hasMatch(input)) {
            _awaitingCallbackTime = false;
            reply = 'Callback canceled. Nothing changed.';
          } else {
            _awaitingCallbackTime = true;
            reply =
                'Of course. When should I call you again? Say one hour, two hours, or call me after 30 minutes.';
          }
          return;
        }
        if (widget.onSnooze == null) {
          reply = 'I cannot schedule a callback on this device yet.';
          return;
        }
        _awaitingCallbackTime = false;
        // The request itself authorizes only a local reminder. Discard any pending task action.
        _pending = null;
        _checkStage = null;
        try {
          await widget.onSnooze!(delay);
          callbackScheduled = true;
          reply =
              'No problem. I’ll call you again in ${callbackLabel(delay)}. Your task deadline stays the same.';
        } catch (_) {
          reply =
              'I could not schedule the callback. Check that call reminders and notifications are enabled, then try again.';
        }
        return;
      }
      final lower = input.toLowerCase().replaceAll(RegExp(r'[.!?]+$'), '');
      final yes = RegExp(
        r'^(yes|yeah|yep|confirm|yes please|go ahead|do it)$',
      ).hasMatch(lower);
      final no = RegExp(
        r'^(no|nope|cancel|reject|do not|don.t)$',
      ).hasMatch(lower);
      final pending = _pending;
      if (pending != null) {
        if (yes) {
          _pending = null;
          final ok = await widget.update(
            pending.method,
            pending.path,
            pending.body,
          );
          if (ok) {
            _data = TrackerState(await widget.request('GET', '/state'));
            reply = 'Saved! ${pending.description}. Nice work.';
          } else {
            reply =
                'I couldn’t save that change. Let’s refresh before trying again.';
          }
        } else if (no) {
          _pending = null;
          reply = 'No change made. What would you like to do instead?';
        } else {
          reply = feeling == null || feeling == CoachFeeling.neutral
              ? 'Please say yes to confirm this change, or no to cancel.'
              : '${_emotion.reasonAcknowledgement()} No change has been made. Say yes to confirm, or no to cancel when you’re ready.';
        }
        return;
      }
      final priorOffer = _offeredPlan;
      _offeredPlan = false;
      if (intent == 'plan_day' || intent == 'list_tasks') {
        _checkStage = null;
        reply = intent == 'plan_day'
            ? dayPlan(_data)
            : coachReply('list tasks', _data);
        return;
      }
      if (_checkStage == null && priorOffer && (yes || intent == 'ack')) {
        reply = dayPlan(_data);
        return;
      }
      if (_checkStage == null && priorOffer && (no || intent == 'decline')) {
        reply = 'No problem. We can talk about something else.';
        return;
      }
      if (intent == 'repeat') {
        final prior = _messages.where((m) => m.speaker == 'Coach').lastOrNull;
        reply = prior?.text ?? 'There is nothing to repeat yet.';
        return;
      }
      if (intent == 'fine') {
        _checkStage = null;
        if (wasListeningOnly) {
          reply = 'Good to hear. We can keep talking.';
          return;
        }
        _offeredPlan = true;
        reply = 'Good to hear! Shall we plan today’s priorities?';
        return;
      }
      if (_checkStage == null && (intent == 'ack' || yes)) {
        if (wasListeningOnly) {
          reply = 'I’m listening. Take your time.';
          return;
        }
        _offeredPlan = true;
        reply = 'Got it. Shall we plan today’s priorities?';
        return;
      }
      if (_checkStage == null && intent == 'decline') {
        reply = 'No problem. What would you like to talk about instead?';
        return;
      }

      final task = _callTask;
      final direct = proposeCoach(input, _data);
      if (_checkStage != null && direct != null) _checkStage = null;
      if (task != null &&
          RegExp(
            r'^(?:resume|restart|continue) (?:the )?check.in$',
            caseSensitive: false,
          ).hasMatch(input)) {
        _emotion.resumeReview();
        _checkStage = 'status';
        reply = _emotion.checkInGreeting(text(task, 'title'));
        return;
      }
      if (task != null && _checkStage == 'status') {
        if (yes ||
            RegExp(
              r'^(done|finished|completed|i finished it|i did it|yes i finished(?: it)?|yes it is done)$',
            ).hasMatch(lower)) {
          _pending = taskCheckIn(task, 'done');
          _checkStage = null;
          reply =
              'Great! ${_pending!.description}? Say yes to confirm or no to cancel.';
          return;
        }
        final reason = RegExp(
          r'^(?:not done|not yet|i didn.t finish(?: it)?|no)[, ]+(?:because|as)\s+(.+)$',
          caseSensitive: false,
        ).firstMatch(input)?.group(1);
        if (reason != null && reason.length <= 1000) {
          _checkStage = null;
          _pending = taskCheckIn(task, 'not_done', reason: reason);
          reply =
              '${_emotion.reasonAcknowledgement()} ${_pending!.description}? Say yes to save the reason or no to cancel.';
          return;
        }
        if (no ||
            RegExp(
              r'^(not done|not yet|unfinished|i didn.t finish(?: it)?)$',
            ).hasMatch(lower)) {
          _checkStage = 'reason';
          reply = _emotion.reasonPrompt();
          return;
        }
        if (feeling != null && feeling != CoachFeeling.neutral) {
          _checkStage = null;
          reply =
              'We can pause the task check-in. ${_emotion.conversationReply(input, feeling)} Say “resume check-in” whenever you’re ready.';
          return;
        }
      }
      if (task != null &&
          _checkStage == 'reason' &&
          direct == null &&
          socialIntent == null &&
          publicQuestion(input) == null) {
        _checkStage = null;
        if (no || input.length > 1000 || yes) {
          reply =
              'No changes made. You can tell me the reason whenever you’re ready.';
        } else {
          _pending = taskCheckIn(task, 'not_done', reason: input);
          reply =
              '${_emotion.reasonAcknowledgement()} ${_pending!.description}? Say yes to save it or no to cancel.';
        }
        return;
      }
      final search = RegExp(
        r'^(?:search(?: the)? web for|search for|look up|research)\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(input);
      if (search != null) {
        reply = await _searchPublic(_clean(search[1]!));
        return;
      }
      final proposal = direct;
      if (proposal == null && intent == 'task_help') {
        reply =
            'Sure. Tell me the task name and what you want to do with it. I’ll ask before saving any change.';
        return;
      }
      if (proposal == null &&
          intent == 'public_topic' &&
          publicQuestion(input) == null) {
        reply =
            'What topic are you curious about? I can look up public sources.';
        return;
      }
      if (proposal == null && socialIntent != null) {
        reply = simpleChatReply(
          socialIntent,
          name: _data.coachName,
          fromVoice: fromVoice,
          callMode: widget.callMode,
          micEnabled: _voiceConversation || _oneShot,
          micListening: wasListening,
          now: istNow(DateTime.now()),
        );
        return;
      }
      final public = proposal == null ? publicQuestion(input) : null;
      if (public != null) {
        reply = await _searchPublic(public);
        return;
      }
      if (proposal != null) {
        _pending = proposal;
        reply = widget.callMode
            ? '${proposal.description}? Say yes to confirm or no to cancel.'
            : 'I can do that. ${proposal.description}?';
      } else {
        final emotionReply = _emotion.conversationReply(input, feeling);
        final gentleMotivation =
            RegExp(
              r'^(?:motivate me|encourage me|i need motivation)$',
              caseSensitive: false,
            ).hasMatch(input) &&
            [
              CoachFeeling.sad,
              CoachFeeling.stressed,
              CoachFeeling.tired,
              CoachFeeling.frustrated,
            ].contains(_emotion.feeling);
        reply =
            emotionReply ??
            (gentleMotivation
                ? 'You don’t have to do everything today. A little progress counts. Would one five-minute step feel manageable?'
                : coachReply(input, _data));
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
        if (reply.isNotEmpty) {
          _messages.add(CoachMessage('Coach', reply));
          _emotion.rememberReply(reply);
        }
        setState(() {
          _sending = false;
          while (_messages.length > 100) {
            _messages.removeAt(0);
          }
        });
        final speak = _voiceConversation;
        if (callbackScheduled) setState(() => _voiceConversation = false);
        if (reply.isNotEmpty && speak) await _speak(reply);
        if (callbackScheduled && mounted) {
          await widget.onCallbackScheduled?.call();
        }
      }
    }
  }

  Future<void> _openCall() async {
    if (_listening ||
        _voiceConversation ||
        _speaking ||
        _oneShot ||
        _startingMic) {
      await _setVoiceConversation(false);
    }
    if (!mounted) return;
    await widget.onCall?.call();
    if (mounted) setState(() {});
  }

  Widget _bubble(CoachMessage message, double width) {
    final own = message.speaker == 'You';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: own
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!own) ...[
            CircleAvatar(
              radius: 16,
              backgroundColor: panel,
              backgroundImage: const AssetImage('assets/logo.png'),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width * .82),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: own ? crimson.withValues(alpha: .90) : panel,
                  border: Border.all(
                    color: own ? crimson : border.withValues(alpha: .50),
                  ),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(own ? 18 : 4),
                    bottomRight: Radius.circular(own ? 4 : 18),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: SelectableText(
                    message.text,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.45,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = _data.coachName;
    final disabled = _sending || widget.busy;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.callMode)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                decoration: const BoxDecoration(
                  color: panel,
                  border: Border(bottom: BorderSide(color: border)),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 23,
                      backgroundImage: AssetImage('assets/logo.png'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Text(
                            'Your personal coach',
                            style: TextStyle(color: ice, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filled(
                      tooltip: 'Call coach',
                      onPressed: disabled || widget.onCall == null
                          ? null
                          : _openCall,
                      style: IconButton.styleFrom(
                        backgroundColor: crimson,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.call),
                    ),
                    IconButton(
                      tooltip: 'Read last reply',
                      onPressed: disabled
                          ? null
                          : () {
                              final replies = _messages.where(
                                (m) => m.speaker == 'Coach',
                              );
                              if (replies.isNotEmpty) {
                                unawaited(_speak(replies.last.text));
                              }
                            },
                      icon: const Icon(Icons.volume_up_outlined),
                    ),
                    IconButton(
                      tooltip: 'Coach settings',
                      onPressed: disabled ? null : widget.onSettings,
                      icon: const Icon(Icons.more_vert),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(14, 20, 14, 12),
                  itemCount: _messages.length + (_sending ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_sending && index == 0) {
                      return const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Thinking…', style: TextStyle(color: ice)),
                      );
                    }
                    final offset = index - (_sending ? 1 : 0);
                    return _bubble(
                      _messages[_messages.length - 1 - offset],
                      constraints.maxWidth,
                    );
                  },
                ),
              ),
            ),
            if (_pending != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: panel,
                  border: Border.all(color: crimson),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _pending!.description,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: disabled ? null : () => send('no'),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: disabled ? null : () => send('yes'),
                            child: const Text('Confirm'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            if (_voiceStatus != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 5),
                child: Text(
                  _voiceStatus!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: ice),
                ),
              ),
            if (!widget.callMode && _messages.length <= 1)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    for (final suggestion in [
                      'List tasks',
                      'How am I doing?',
                      'List projects',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(suggestion),
                          onPressed: disabled
                              ? null
                              : () => send(suggestion.replaceAll('?', '')),
                        ),
                      ),
                  ],
                ),
              ),
            SafeArea(
              top: false,
              bottom: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                color: midnight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: panel,
                    border: Border.all(color: border),
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(
                        tooltip: _wantsMic
                            ? 'Mute microphone'
                            : 'Start microphone',
                        onPressed: disabled
                            ? null
                            : () async {
                                await _setVoiceConversation(!_wantsMic);
                              },
                        icon: Icon(
                          _listening
                              ? Icons.mic
                              : (_wantsMic ? Icons.mic_none : Icons.mic_off),
                          color: _listening ? crimson : ice,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 1000,
                          keyboardType: TextInputType.multiline,
                          onSubmitted: (_) => send(),
                          decoration: InputDecoration(
                            hintText: 'Message $name…',
                            isDense: true,
                            counterText: '',
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Send message',
                        onPressed: disabled ? null : () => send(),
                        color: Colors.white,
                        style: IconButton.styleFrom(backgroundColor: crimson),
                        icon: const Icon(Icons.arrow_upward_rounded),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
