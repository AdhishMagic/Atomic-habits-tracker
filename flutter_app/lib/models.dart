import 'api.dart';

class TrackerState {
  final List<Json> tasks;
  final List<Json> projects;
  final List<Json> subtasks;
  final List<Json> checkins;
  final List<Json> reportHistory;
  final Json coachProfile;
  final Json coachPreferences;
  final int archiveEligible;
  final int expiredRecovery;
  TrackerState(Json data)
    : tasks = _rows(data['tasks']),
      projects = _rows(data['projects']),
      subtasks = _rows(data['subtasks']),
      checkins = _rows(data['checkins']),
      reportHistory = _rows(data['reportHistory']),
      coachProfile = _map(data['coachProfile']),
      coachPreferences = _map(data['coachPreferences']),
      archiveEligible = (data['archiveEligible'] as num?)?.toInt() ?? 0,
      expiredRecovery = (data['expiredRecovery'] as num?)?.toInt() ?? 0;
  static Json _map(Object? x) => x is Map ? Map<String, dynamic>.from(x) : {};
  static List<Json> _rows(Object? x) =>
      x is List ? x.whereType<Map>().map((e) => _map(e)).toList() : [];
  // Treat the old product-name default as the new default, while preserving
  // all other user-chosen coach names.
  String get coachName {
    final name = text(coachProfile, 'coach_name').trim();
    return name.isEmpty || name == 'Atomic Habit' ? 'Spidey' : name;
  }

  List<Json> get active => tasks.where((t) => t['deleted_at'] == null).toList();
  List<Json> get recovery =>
      tasks.where((t) => t['deleted_at'] != null).toList();
  List<Json> forProject(String id) =>
      active.where((t) => t['project_id'] == id).toList();
  List<Json> forTask(String id) =>
      subtasks.where((t) => t['task_id'] == id).toList();
  List<Json> today(DateTime now) {
    final day = istDay(now);
    return active
        .where(
          (t) =>
              text(t, 'starts_at').startsWith(day) ||
              text(t, 'due_at').startsWith(day) ||
              (text(t, 'status') == 'done' && _completedOn(t, day)),
        )
        .toList();
  }

  static bool _completedOn(Json t, String day) {
    final value = DateTime.tryParse(text(t, 'completed_at'));
    return value != null && istDay(value) == day;
  }
}

String text(Json row, String key, [String fallback = '']) =>
    row[key]?.toString() ?? fallback;
DateTime istNow(DateTime value) =>
    value.toUtc().add(const Duration(hours: 5, minutes: 30));
String istDay(DateTime value) =>
    istNow(value).toIso8601String().substring(0, 10);
String localSchedule(DateTime date, int hour, int minute) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}T${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
