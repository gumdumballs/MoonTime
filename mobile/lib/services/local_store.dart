import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Client-side cache + offline outbox (section 3.4: "immediate data caching ... eliminating
/// data loss during poor connectivity").
///
/// Every change is written here first; the outbox is replayed to POST /sync when the server is
/// reachable. Server endpoints are idempotent (upsert by date), so replaying twice is harmless.
class LocalStore {
  late SharedPreferences _p;

  Future<void> init() async => _p = await SharedPreferences.getInstance();

  dynamic read(String key) {
    final s = _p.getString(key);
    return s == null ? null : jsonDecode(s);
  }

  Future<void> write(String key, Object? value) => _p.setString(key, jsonEncode(value));

  // ---- outbox
  static const _outboxKey = 'outbox';

  List<Map<String, dynamic>> get outbox =>
      ((read(_outboxKey) as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  /// Queue a change. Later edits of the same item replace earlier queued ones.
  Future<void> enqueue(String type, String key, Map<String, dynamic> payload) async {
    final items = outbox..removeWhere((e) => e['type'] == type && e['key'] == key);
    items.add({'type': type, 'key': key, 'payload': payload});
    await write(_outboxKey, items);
  }

  Future<void> clearOutbox(List<Map<String, dynamic>> sent) async {
    // Compare whole items so an edit queued while the sync was in flight is kept.
    final sentItems = sent.map(jsonEncode).toSet();
    final remaining = outbox.where((e) => !sentItems.contains(jsonEncode(e))).toList();
    await write(_outboxKey, remaining);
  }

  Future<void> clearAll() => _p.clear();
}
