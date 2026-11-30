import 'package:intl/intl.dart';

final _ymd = DateFormat('yyyy-MM-dd');
String ymd(DateTime d) => _ymd.format(d);
DateTime parseYmd(String s) => DateTime.parse(s);
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime today() => dateOnly(DateTime.now());
DateTime? _d(dynamic v) => v == null ? null : parseYmd(v as String);

const flowLevels = ['none', 'spotting', 'light', 'medium', 'heavy'];

const moods = <String, String>{
  'happy': '😊',
  'calm': '😌',
  'energetic': '⚡',
  'neutral': '😐',
  'sad': '😢',
  'anxious': '😰',
  'irritated': '😠',
  'depressed': '😞',
  'confused': '😕',
};

/// Symptom catalogue (Figure 3.6) -> emoji.
const symptomEmoji = <String, String>{
  'cramps': '😣',
  'headache': '🤕',
  'fatigue': '🥱',
  'depressed': '😞',
  'abdominal_pain': '🫃',
  'mood_swings': '🎭',
  'cold': '🥶',
  'nausea': '🤢',
  'bloating': '🎈',
  'irritated': '😠',
  'sad': '😢',
  'confused': '😕',
  'cravings': '🍫',
  'acne': '🔴',
  'insomnia': '🌙',
  'backaches': '💢',
  'breast_tenderness': '💗',
};

String pretty(String key) {
  final s = key.replaceAll('_', ' ');
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

class Cycle {
  final int? id; // null while only stored locally
  final DateTime start;
  final DateTime? end;
  final int? lengthDays;
  final int? periodDays;
  final String? flow;

  Cycle({this.id, required this.start, this.end, this.lengthDays, this.periodDays, this.flow});

  factory Cycle.fromJson(Map<String, dynamic> j) => Cycle(
        id: j['cycle_id'] as int?,
        start: parseYmd(j['start_date'] as String),
        end: _d(j['end_date']),
        lengthDays: j['cycle_length_days'] as int?,
        periodDays: j['period_duration_days'] as int?,
        flow: j['flow_intensity'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'cycle_id': id,
        'start_date': ymd(start),
        'end_date': end == null ? null : ymd(end!),
        'cycle_length_days': lengthDays,
        'period_duration_days': periodDays,
        'flow_intensity': flow,
      };

  Cycle copyWith({DateTime? end}) =>
      Cycle(id: id, start: start, end: end ?? this.end, lengthDays: lengthDays, periodDays: periodDays, flow: flow);
}

class SymptomEntry {
  final String name;
  final int severity;
  const SymptomEntry(this.name, [this.severity = 2]);

  factory SymptomEntry.fromJson(Map<String, dynamic> j) =>
      SymptomEntry((j['symptom_name'] ?? j['name']) as String, (j['severity'] as int?) ?? 2);
  Map<String, dynamic> toJson() => {'name': name, 'severity': severity};
}

class DailyLog {
  final DateTime date;
  final String? flow;
  final int? pain;
  final String? mood;
  final String? notes;
  final List<SymptomEntry> symptoms;

  DailyLog({required this.date, this.flow, this.pain, this.mood, this.notes, this.symptoms = const []});

  bool get isEmpty => flow == null && pain == null && mood == null && (notes ?? '').isEmpty && symptoms.isEmpty;

  factory DailyLog.fromJson(Map<String, dynamic> j) => DailyLog(
        date: parseYmd(j['log_date'] as String),
        flow: j['flow_intensity'] as String?,
        pain: j['pain_intensity'] as int?,
        mood: j['mood'] as String?,
        notes: j['notes'] as String?,
        symptoms: ((j['symptoms'] as List?) ?? []).map((e) => SymptomEntry.fromJson(e as Map<String, dynamic>)).toList(),
      );

  /// Body for PUT /logs/{date} and items of POST /sync.
  Map<String, dynamic> toApi() => {
        'flow_intensity': flow,
        'pain_intensity': pain,
        'mood': mood,
        'notes': (notes ?? '').isEmpty ? null : notes,
        'symptoms': symptoms.map((s) => s.toJson()).toList(),
      };

  Map<String, dynamic> toJson() => {
        'log_date': ymd(date),
        'flow_intensity': flow,
        'pain_intensity': pain,
        'mood': mood,
        'notes': notes,
        'symptoms': symptoms.map((s) => {'symptom_name': s.name, 'severity': s.severity}).toList(),
      };
}

class Forecast {
  final DateTime start;
  final DateTime end;
  final DateTime fertileStart;
  final DateTime fertileEnd;
  final double cycleLength;
  final int uncertainty;
  final double confidence;
  final String method;

  Forecast({
    required this.start,
    required this.end,
    required this.fertileStart,
    required this.fertileEnd,
    required this.cycleLength,
    required this.uncertainty,
    required this.confidence,
    required this.method,
  });

  factory Forecast.fromJson(Map<String, dynamic> j) => Forecast(
        start: parseYmd(j['prediction_start_date'] as String),
        end: parseYmd(j['prediction_end_date'] as String),
        fertileStart: parseYmd(j['ovulation_window_start'] as String),
        fertileEnd: parseYmd(j['ovulation_window_end'] as String),
        cycleLength: (j['predicted_cycle_length'] as num).toDouble(),
        uncertainty: j['uncertainty_days'] as int,
        confidence: (j['confidence_score'] as num).toDouble(),
        method: j['method'] as String,
      );

  Map<String, dynamic> toJson() => {
        'prediction_start_date': ymd(start),
        'prediction_end_date': ymd(end),
        'ovulation_window_start': ymd(fertileStart),
        'ovulation_window_end': ymd(fertileEnd),
        'predicted_cycle_length': cycleLength,
        'uncertainty_days': uncertainty,
        'confidence_score': confidence,
        'method': method,
      };
}

class Dashboard {
  final String name;
  final int? cycleDay;
  final String? phase;
  final int? daysUntilNext;
  final String message;
  final bool irregular;
  final List<Forecast> upcoming;
  final bool offline;

  Dashboard({
    required this.name,
    this.cycleDay,
    this.phase,
    this.daysUntilNext,
    required this.message,
    required this.irregular,
    required this.upcoming,
    this.offline = false,
  });

  factory Dashboard.fromJson(Map<String, dynamic> j) => Dashboard(
        name: j['name'] as String,
        cycleDay: j['cycle_day'] as int?,
        phase: j['phase'] as String?,
        daysUntilNext: j['days_until_next_period'] as int?,
        message: j['message'] as String,
        irregular: (j['irregular'] as bool?) ?? false,
        upcoming: ((j['upcoming'] as List?) ?? []).map((e) => Forecast.fromJson(e as Map<String, dynamic>)).toList(),
      );
}

class AppUser {
  final int id;
  final String email;
  final String name;
  final int? age;
  final int avgCycleLength;
  final int avgPeriodLength;
  final bool profileCompleted;

  AppUser({
    required this.id,
    required this.email,
    required this.name,
    this.age,
    required this.avgCycleLength,
    required this.avgPeriodLength,
    required this.profileCompleted,
  });

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['user_id'] as int,
        email: j['email'] as String,
        name: j['name'] as String,
        age: j['age'] as int?,
        avgCycleLength: j['avg_cycle_length'] as int,
        avgPeriodLength: j['avg_period_length'] as int,
        profileCompleted: j['profile_completed'] as bool,
      );

  Map<String, dynamic> toJson() => {
        'user_id': id,
        'email': email,
        'name': name,
        'age': age,
        'avg_cycle_length': avgCycleLength,
        'avg_period_length': avgPeriodLength,
        'profile_completed': profileCompleted,
      };
}

class Post {
  final int id;
  final String title;
  final String body;
  final String author;
  final bool mine;
  final int likes;
  final DateTime createdAt;

  Post.fromJson(Map<String, dynamic> j)
      : id = j['post_id'] as int,
        title = j['title'] as String,
        body = j['body'] as String,
        author = j['author'] as String,
        mine = j['mine'] as bool,
        likes = j['likes'] as int,
        createdAt = DateTime.parse(j['created_at'] as String);
}
