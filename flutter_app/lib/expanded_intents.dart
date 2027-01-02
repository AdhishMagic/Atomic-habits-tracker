import 'dart:math' as math;
import 'dart:convert';
import 'clinc_intent_weights.dart';

// Lazily decode one compact model instead of thousands of Dart AST literals.
final _model = jsonDecode(clincModelJson) as Map<String, dynamic>;
final _labels = (_model['labels'] as List).cast<String>();
final _bias = (_model['bias'] as List).cast<int>();
final _weights = _model['weights'] as Map<String, dynamic>;
final _scale = _model['scale'] as int;
final _threshold = (_model['threshold'] as num).toDouble();
final _margin = (_model['margin'] as num).toDouble();

/// Human-labelled CLINC150 + planner-domain model. An abstaining, read-only
/// conversational classifier, never a grant to execute task mutations.
String? humanChatIntent(String input) {
  final words = RegExp('[a-z]+')
      .allMatches(input.toLowerCase().replaceAll('’', "'").replaceAll("'", ''))
      .map((m) => m[0]!)
      .toList();
  final features = <String>{
    ...words,
    for (var i = 1; i < words.length; i++) '${words[i - 1]}_${words[i]}',
  };
  for (final word in words) {
    if (word.length < 4) continue;
    final padded = '_${word}_';
    for (final n in [3, 4]) {
      for (var i = 0; i + n <= padded.length; i++) {
        features.add('c$n:${padded.substring(i, i + n)}');
      }
    }
  }
  final scores = List<int>.from(_bias);
  var matched = 0;
  for (final f in features) {
    final w = _weights[f] as List?;
    if (w == null) continue;
    matched++;
    for (var i = 0; i < scores.length; i++) {
      scores[i] += w[i] as int;
    }
  }
  if (matched == 0) return null;
  final max = scores.reduce(math.max);
  final exps = scores.map((s) => math.exp((s - max) / _scale)).toList();
  final total = exps.reduce((a, b) => a + b);
  final order = List<int>.generate(scores.length, (i) => i)
    ..sort((a, b) => scores[b].compareTo(scores[a]));
  final first = exps[order[0]] / total, second = exps[order[1]] / total;
  if (first < _threshold || first - second < _margin) return null;
  final label = _labels[order[0]];
  return label == 'other' ? null : label;
}

String? expandedIntent(String input) {
  final s = input
      .toLowerCase()
      .trim()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'[.!?]+$'), '');
  if (s.isEmpty) return null;
  // Short conversational responses are grounded in the previous turn by
  // the caller. A classifier is NEVER used to confirm a write.
  if (RegExp(
    r'^(?:yes|yeah|yep|sure|yes please|alright|sounds good|okay sure|go ahead)$',
  ).hasMatch(s)) {
    return 'ack';
  }
  if (RegExp(
    r'^(?:no|nope|no thanks|not now|not right now|maybe later)$',
  ).hasMatch(s)) {
    return 'decline';
  }
  if (RegExp(
    r"^(?:fine|good|all good|not bad|okay|alright|i(?:'m| am) (?:fine|good|okay|alright)|i(?:'m| am) doing (?:fine|well|good)|doing well)(?: thanks)?$",
  ).hasMatch(s)) {
    return 'fine';
  }
  if (RegExp(
    r"^(?:please\s+)?(?:plan (?:my |the |for the |for my )?day|plan (?:for )?today|make (?:a |my )?(?:daily |day )?plan(?: for today)?|what(?:'s| is) (?:my |the )?plan (?:for today|for the day)|what should i (?:do|focus on)(?: today| now)?|what(?:'s| is) next|today.s plan|daily plan|help me plan (?:my day|today))$",
  ).hasMatch(s)) {
    return 'plan_day';
  }
  if (RegExp(
    r'^(?:list|show|read|review) (?:my |all |the )?(?:open |pending |unfinished )?tasks$|^(?:what tasks are left|what tasks do i have|what is on my task list|what do i have to do today)$',
  ).hasMatch(s)) {
    return 'list_tasks';
  }
  if (RegExp(
    r'^(?:repeat|repeat that|say that again|what did you say|could you repeat that)$',
  ).hasMatch(s)) {
    return 'repeat';
  }
  // Explicit actions/search are already handled by the governed intent
  // engine. Do not use the statistical model to infer a write.
  if (RegExp(
    r'^(?:(?:please|can you|could you|would you)\s+)?(?:create|add|complete|finish|delete|remove|rename|update|move|schedule|reschedule|start|restore|mark|set|search|research|look up|call me|remind me)\b',
  ).hasMatch(s)) {
    return null;
  }

  final label = humanChatIntent(s);
  // Never infer an affirmative, consent or a neutral mood from uncertain
  // human-data categories. Only explicit short phrases above can do that.
  if (['fine', 'ack', 'decline'].contains(label)) return null;
  if (label == 'identity' &&
      !RegExp(r'\b(?:you|your|bot|assistant|edith|spidey)\b').hasMatch(s)) {
    return null;
  }
  if (label == 'task_help' &&
      !RegExp(
        r'\b(?:task|tasks|calendar|schedule|project|remind|reminder|timer|alarm)\b',
      ).hasMatch(s)) {
    return null;
  }
  if (label == 'plan_day' &&
      !RegExp(
        r'\b(?:plan|calendar|schedule|agenda|today|day|busy|priority|priorities|work|meeting)\b',
      ).hasMatch(s)) {
    return null;
  }
  if (label == 'list_tasks' &&
      !RegExp(
        r'\b(?:task|tasks|list|todo|to do|pending|unfinished|checklist)\b',
      ).hasMatch(s)) {
    return null;
  }
  if (label == 'time' && !RegExp(r'\b(?:time|clock|hour)\b').hasMatch(s)) {
    return null;
  }
  if (label == 'date' &&
      !RegExp(r'\b(?:date|day|today|weekday)\b').hasMatch(s)) {
    return null;
  }
  return label;
}
