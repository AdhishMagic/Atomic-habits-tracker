// Callback timing is separate from task deadlines and requires a clear request.
final _callbackVerb = RegExp(
  r'\b(?:call\s+me(?:\s+back)?|call\s+back|remind\s+me|update\s+me|check\s+in(?:\s+with\s+me)?|ping\s+me)\b',
  caseSensitive: false,
);
final _callbackNegation = RegExp(
  r"\b(?:do not|don.t|never)\s+(?:call|remind|update|check|ping)\b",
  caseSensitive: false,
);

bool wantsCallback(String phrase) {
  if (_callbackNegation.hasMatch(phrase)) return false;
  return _callbackVerb.hasMatch(phrase) ||
      RegExp(r'^\s*(?:in|after)\s+', caseSensitive: false).hasMatch(phrase);
}

Duration? parseCallbackDelay(String phrase) {
  if (!wantsCallback(phrase)) return null;
  final verb = _callbackVerb.firstMatch(phrase);
  var tail = (verb == null ? phrase : phrase.substring(verb.end)).toLowerCase();
  final timing = RegExp(r'\b(?:in|after)\s+').firstMatch(tail);
  if (timing == null) return null;
  tail = tail
      .substring(timing.end)
      .replaceAll(RegExp(r'\bhalf (?:an? )?hour\b'), '30 minutes');
  final matches = RegExp(
    r'\b(\d{1,3}|one|two|three|four|five|six|seven|eight|nine|ten|an|a)\s*(hours?|hrs?|h|minutes?|mins?|m)\b',
  ).allMatches(tail).toList();
  // Multiple choices, negation or mixed durations are not a single clear instruction.
  if (matches.length != 1 || RegExp(r'\b(?:or|not)\b').hasMatch(tail)) {
    return null;
  }
  final amountText = matches.single[1]!;
  final words = {
    'a': 1,
    'an': 1,
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
  };
  final amount = int.tryParse(amountText) ?? words[amountText];
  if (amount == null) return null;
  final minutes = matches.single[2]!.startsWith('h') ? amount * 60 : amount;
  return minutes >= 1 && minutes <= 1440 ? Duration(minutes: minutes) : null;
}

String callbackLabel(Duration delay) => delay.inMinutes % 60 == 0
    ? '${delay.inHours} ${delay.inHours == 1 ? 'hour' : 'hours'}'
    : '${delay.inMinutes} ${delay.inMinutes == 1 ? 'minute' : 'minutes'}';

bool isStandaloneCall(String key) =>
    key.startsWith('test@') || key.startsWith('manual@');

List<({String key, DateTime at})> callReminderPlan(
  List<Map<String, dynamic>> tasks,
  Set<String> seen,
  Map<String, int> snoozes,
  DateTime now,
) {
  final candidates = <({String key, DateTime at})>[];
  void add(String key, DateTime at) {
    if (!seen.contains(key) &&
        !at.isBefore(now.subtract(const Duration(hours: 24))) &&
        !at.isAfter(now.add(const Duration(days: 30)))) {
      candidates.add((key: key, at: at));
    }
  }

  for (final task in tasks) {
    if (task['deleted_at'] != null || task['status'] == 'done') continue;
    final due = (task['due_at']?.toString() ?? '');
    if ((task['id']?.toString() ?? '').isEmpty || due.length != 16) continue;
    final parsed = DateTime.tryParse('$due:00+05:30');
    if (parsed == null) continue;
    final key = '${(task['id']?.toString() ?? '')}@$due';
    final snoozed = snoozes[key];
    add(
      key,
      snoozed == null
          ? parsed.add(const Duration(minutes: 5))
          : DateTime.fromMillisecondsSinceEpoch(snoozed),
    );
  }
  for (final entry in snoozes.entries) {
    if (isStandaloneCall(entry.key)) {
      add(entry.key, DateTime.fromMillisecondsSinceEpoch(entry.value));
    }
  }
  candidates.sort((a, b) => a.at.compareTo(b.at));
  return candidates;
}

List<String> dueCallKeys(
  List<Map<String, dynamic>> tasks,
  Set<String> seen,
  DateTime now, {
  Map<String, int> snoozes = const {},
}) => callReminderPlan(
  tasks,
  seen,
  snoozes,
  now,
).where((item) => !item.at.isAfter(now)).map((item) => item.key).toList();
