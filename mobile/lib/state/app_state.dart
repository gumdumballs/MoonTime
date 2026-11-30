import 'package:flutter/foundation.dart';

import '../models.dart';
import '../services/api_client.dart';
import '../services/local_predictor.dart';
import '../services/local_store.dart';

enum AuthStatus { unknown, signedOut, needsProfile, signedIn }

/// Single source of truth for the UI. Writes go to the local cache first, then to the server.
class AppState extends ChangeNotifier {
  AppState(this.api, this.store);

  final ApiClient api;
  final LocalStore store;

  AuthStatus status = AuthStatus.unknown;
  AppUser? user;
  List<Cycle> cycles = [];
  final Map<String, DailyLog> logs = {}; // key: yyyy-MM-dd
  Dashboard? dashboard;
  Map<String, dynamic>? insights;
  bool syncing = false;
  String? lastError;

  int get pendingChanges => store.outbox.length;

  // ------------------------------------------------------------------ lifecycle
  Future<void> bootstrap() async {
    await store.init();
    _loadCache();
    if (!await api.restoreSession()) {
      status = AuthStatus.signedOut;
      notifyListeners();
      return;
    }
    status = user == null
        ? AuthStatus.unknown
        : (user!.profileCompleted ? AuthStatus.signedIn : AuthStatus.needsProfile);
    notifyListeners();
    await refresh();
  }

  void _loadCache() {
    final u = store.read('user');
    if (u != null) user = AppUser.fromJson(Map<String, dynamic>.from(u as Map));
    cycles = ((store.read('cycles') as List?) ?? [])
        .map((e) => Cycle.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    logs.clear();
    for (final e in (store.read('logs') as List?) ?? []) {
      final l = DailyLog.fromJson(Map<String, dynamic>.from(e as Map));
      logs[ymd(l.date)] = l;
    }
    final i = store.read('insights');
    if (i != null) insights = Map<String, dynamic>.from(i as Map);
    _localDashboard();
  }

  Future<void> _saveCache() async {
    await store.write('user', user?.toJson());
    await store.write('cycles', cycles.map((c) => c.toJson()).toList());
    await store.write('logs', logs.values.map((l) => l.toJson()).toList());
    await store.write('insights', insights);
  }

  /// Pull everything from the server (after pushing queued offline changes).
  Future<void> refresh() async {
    try {
      await syncOutbox();
      final me = await api.get('/me');
      user = AppUser.fromJson(me as Map<String, dynamic>);
      status = user!.profileCompleted ? AuthStatus.signedIn : AuthStatus.needsProfile;
      if (status == AuthStatus.signedIn) {
        final results = await Future.wait([api.get('/cycles'), api.get('/logs'), api.get('/dashboard')]);
        cycles = (results[0] as List).map((e) => Cycle.fromJson(e as Map<String, dynamic>)).toList();
        _mergeServerLogs(results[1] as List);
        dashboard = Dashboard.fromJson(results[2] as Map<String, dynamic>);
        await _saveCache();
        loadInsights(); // not awaited: charts can arrive a moment later
      }
      lastError = null;
    } on ApiException catch (e) {
      if (e.status == 401) {
        await logout();
        return;
      }
      lastError = e.isNetwork ? 'Offline — showing saved data' : e.message;
      if (status == AuthStatus.unknown && user != null) {
        status = user!.profileCompleted ? AuthStatus.signedIn : AuthStatus.needsProfile;
      }
      _localDashboard();
    }
    notifyListeners();
  }

  void _mergeServerLogs(List serverLogs) {
    final pendingDates = store.outbox.where((e) => e['type'] == 'log').map((e) => e['key']).toSet();
    final fresh = <String, DailyLog>{};
    for (final e in serverLogs) {
      final l = DailyLog.fromJson(e as Map<String, dynamic>);
      fresh[ymd(l.date)] = l;
    }
    // Keep local edits that have not reached the server yet.
    for (final k in pendingDates) {
      if (logs.containsKey(k)) fresh[k as String] = logs[k]!;
    }
    logs
      ..clear()
      ..addAll(fresh);
  }

  Future<void> loadInsights() async {
    try {
      insights = Map<String, dynamic>.from(await api.get('/insights') as Map);
      await store.write('insights', insights);
      notifyListeners();
    } on ApiException catch (_) {}
  }

  /// Offline dashboard computed on-device from cached cycles.
  void _localDashboard() {
    if (user == null) return;
    final fc = LocalPredictor.forecast(cycles, baseline: user!.avgCycleLength, basePeriod: user!.avgPeriodLength);
    int? day;
    String? phase;
    var msg = 'Log your last period to start getting predictions.';
    if (cycles.isNotEmpty && fc.isNotEmpty) {
      final current = cycles.reduce((a, b) => a.start.isAfter(b.start) ? a : b);
      day = today().difference(current.start).inDays + 1;
      phase = LocalPredictor.phaseForDay(day, current.periodDays ?? user!.avgPeriodLength, fc.first.cycleLength);
      msg = 'Your period is likely to start around ${_monthDay(fc.first.start)}.';
    }
    dashboard = Dashboard(
      name: user!.name,
      cycleDay: day,
      phase: phase,
      daysUntilNext: fc.isEmpty ? null : fc.first.start.difference(today()).inDays,
      message: msg,
      irregular: dashboard?.irregular ?? false,
      upcoming: fc,
      offline: true,
    );
  }

  static String _monthDay(DateTime d) {
    const m = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
      'November', 'December'];
    return '${m[d.month - 1]} ${d.day}';
  }

  // ------------------------------------------------------------------ auth
  Future<void> login(String email, String password) async {
    await api.login(email, password);
    await refresh();
  }

  Future<void> register(String name, String email, String password) async {
    await api.register(name, email, password);
    await refresh();
  }

  Future<void> logout() async {
    await api.logout();
    await store.clearAll();
    user = null;
    cycles = [];
    logs.clear();
    dashboard = null;
    insights = null;
    status = AuthStatus.signedOut;
    notifyListeners();
  }

  Future<void> deleteAccount() async {
    await api.delete('/me');
    await logout();
  }

  Future<void> saveProfile({String? name, int? age, int? cycleLength, int? periodLength, DateTime? lastPeriod}) async {
    final j = await api.put('/me/profile', {
      if (name != null) 'name': name,
      if (age != null) 'age': age,
      if (cycleLength != null) 'avg_cycle_length': cycleLength,
      if (periodLength != null) 'avg_period_length': periodLength,
      if (lastPeriod != null) 'last_period_start': ymd(lastPeriod),
    });
    user = AppUser.fromJson(j as Map<String, dynamic>);
    await refresh();
  }

  // ------------------------------------------------------------------ tracking (offline-first)
  Cycle? get currentCycle =>
      cycles.isEmpty ? null : cycles.reduce((a, b) => a.start.isAfter(b.start) ? a : b);

  bool get periodOngoing {
    final c = currentCycle;
    if (c == null || c.end != null) return false;
    return today().difference(c.start).inDays < 15;
  }

  Future<String?> startPeriod(DateTime day) async {
    day = dateOnly(day);
    if (day.isAfter(today())) return "You can't start a period in the future";
    if (cycles.any((c) => c.start == day)) return 'A period already starts on this day';
    cycles = [...cycles, Cycle(start: day)]..sort((a, b) => a.start.compareTo(b.start));
    await store.enqueue('cycle', ymd(day), {'start_date': ymd(day)});
    return _afterLocalChange();
  }

  Future<String?> endPeriod(DateTime day) async {
    final c = currentCycle;
    if (c == null) return 'No period to end';
    day = dateOnly(day);
    if (day.isBefore(c.start)) return 'End date must be after the start date';
    if (day.isAfter(today())) return "You can't end a period in the future";
    if (day.difference(c.start).inDays > 15) return 'A period longer than 15 days is not valid';
    cycles = cycles.map((x) => x.start == c.start ? x.copyWith(end: day) : x).toList();
    await store.enqueue('cycle', ymd(c.start), {'start_date': ymd(c.start), 'end_date': ymd(day)});
    return _afterLocalChange();
  }

  /// Validates and saves a daily log. Returns an error message, or null on success.
  Future<String?> saveLog(DailyLog log) async {
    if (log.date.isAfter(today())) return "You can't log a day in the future";
    if (log.isEmpty) return 'Please select at least one symptom, mood, flow or pain level';
    if (log.pain != null && (log.pain! < 1 || log.pain! > 10)) return 'Pain must be between 1 and 10';
    final key = ymd(log.date);
    logs[key] = log;
    await store.enqueue('log', key, {'log_date': key, ...log.toApi()});
    return _afterLocalChange();
  }

  Future<String?> _afterLocalChange() async {
    _localDashboard();
    await _saveCache();
    notifyListeners();
    await refresh(); // pushes the outbox and pulls fresh predictions when online
    return null;
  }

  /// Replay queued offline changes through POST /sync.
  Future<void> syncOutbox() async {
    final items = store.outbox;
    if (items.isEmpty || syncing) return;
    syncing = true;
    notifyListeners();
    try {
      final body = {
        'cycles': items.where((e) => e['type'] == 'cycle').map((e) => e['payload']).toList(),
        'logs': items.where((e) => e['type'] == 'log').map((e) => e['payload']).toList(),
      };
      final res = await api.post('/sync', body) as Map<String, dynamic>;
      final failed = [...(res['cycles'] as List), ...(res['logs'] as List)].where((r) => r['ok'] != true).toList();
      if (failed.isNotEmpty) lastError = 'Some entries were rejected: ${failed.first['error']}';
      // Rejected items are dropped too: retrying invalid data would never succeed.
      await store.clearOutbox(items);
    } finally {
      syncing = false;
    }
  }

  // ------------------------------------------------------------------ reports & community
  Future<({Uint8List bytes, String filename})> exportReport({
    required String format,
    int? lastNCycles,
    DateTime? from,
    DateTime? to,
    bool includeSymptoms = true,
    bool includePredictions = true,
  }) =>
      api.postForFile('/reports', {
        'format': format,
        if (lastNCycles != null) 'last_n_cycles': lastNCycles,
        if (from != null) 'date_range_start': ymd(from),
        if (to != null) 'date_range_end': ymd(to),
        'include_symptoms': includeSymptoms,
        'include_predictions': includePredictions,
      });

  Future<List<Post>> posts(String sort) async =>
      ((await api.get('/community/posts', {'sort': sort})) as List)
          .map((e) => Post.fromJson(e as Map<String, dynamic>))
          .toList();

  Future<void> createPost(String title, String body, bool anonymous) =>
      api.post('/community/posts', {'title': title, 'body': body, 'anonymous': anonymous});

  Future<void> likePost(int id) => api.post('/community/posts/$id/like', {});

  Future<void> deletePost(int id) => api.delete('/community/posts/$id');
}
