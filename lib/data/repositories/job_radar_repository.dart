import 'dart:convert';

import '../../domain/models/job_radar.dart';
import '../seed/seed_merge.dart';
import '../storage/key_value_store.dart';
import 'yt_tracker_repository.dart' show ytDiffCount;

/// 接案雷達的資料（2026-12-10）：關鍵字、找到的貼文、兩組金鑰。
///
/// 關鍵字跟找到的貼文都會 R2 同步（貼文同步是為了多台裝置開著時不要
/// 重複推 Telegram）；Threads／Telegram 的 token 是帳密類，只存本機、不同步。
class JobRadarRepository {
  JobRadarRepository(this._store);

  static const _kwKey = 'job_radar.keywords.v1';
  static const _hitKey = 'job_radar.hits.v1';
  static const _threadsTokenKey = 'job_radar.threads_token';
  static const _tgTokenKey = 'job_radar.tg_token';
  static const _tgChatKey = 'job_radar.tg_chat';
  static const _lastCheckKey = 'job_radar.last_check';

  final KeyValueStore _store;

  static String newId() => DateTime.now().microsecondsSinceEpoch.toString();

  // ── 關鍵字 ──

  Future<List<JobKeyword>> _kwRaw() async {
    final raw = await _store.read(_kwKey);
    if (raw == null) return <JobKeyword>[];
    return (jsonDecode(raw) as List)
        .cast<Map<String, dynamic>>()
        .map(JobKeyword.fromJson)
        .toList();
  }

  Future<void> _kwWrite(List<JobKeyword> all) =>
      _store.write(_kwKey, jsonEncode([for (final k in all) k.toJson()]));

  Future<List<JobKeyword>> loadKeywords() async =>
      (await _kwRaw()).where((k) => k.deletedAt == null).toList();

  Future<List<JobKeyword>> keywordsForUpload() => _kwRaw();

  /// 加一個關鍵字。空白或已經有了（不分大小寫）回 false。
  Future<bool> addKeyword(String word) async {
    final w = word.trim();
    if (w.isEmpty) return false;
    final all = await _kwRaw();
    final dup = all.any(
      (k) => k.deletedAt == null && k.word.toLowerCase() == w.toLowerCase(),
    );
    if (dup) return false;
    final now = DateTime.now();
    all.add(JobKeyword(id: newId(), word: w, addedAt: now, updatedAt: now));
    await _kwWrite(all);
    return true;
  }

  Future<void> deleteKeyword(String id) async {
    final all = await _kwRaw();
    final i = all.indexWhere((k) => k.id == id);
    if (i < 0) return;
    final now = DateTime.now();
    all[i] = all[i].copyWith(updatedAt: now, deletedAt: now);
    await _kwWrite(all);
  }

  Future<int> mergeKeywordsFromCloud(List<JobKeyword> incoming) async {
    if (incoming.isEmpty) return 0;
    final before = await _kwRaw();
    final merged = mergeSeedRecords(
      local: before,
      seed: incoming,
      idOf: (k) => k.id,
      priority: SeedMergePriority.local,
      deletedAtOf: (k) => k.deletedAt,
      updatedAtOf: (k) => k.syncedAt,
    );
    await _kwWrite(merged);
    return ytDiffCount(
      [for (final k in before) k.toJson()],
      [for (final k in merged) k.toJson()],
    );
  }

  // ── 找到的貼文 ──

  Future<List<JobHit>> _hitRaw() async {
    final raw = await _store.read(_hitKey);
    if (raw == null) return <JobHit>[];
    return (jsonDecode(raw) as List)
        .cast<Map<String, dynamic>>()
        .map(JobHit.fromJson)
        .toList();
  }

  Future<void> _hitWrite(List<JobHit> all) =>
      _store.write(_hitKey, jsonEncode([for (final h in all) h.toJson()]));

  /// 全部找到過的，新找到的在前。
  Future<List<JobHit>> loadHits() async {
    final all = await _hitRaw();
    all.sort((a, b) => b.foundAt.compareTo(a.foundAt));
    return all;
  }

  Future<List<JobHit>> hitsForUpload() => _hitRaw();

  /// 把這次搜到的存起來，回傳「以前沒看過」的那幾篇（同一批裡重複的只算一次）。
  Future<List<JobHit>> addFound(List<JobHit> found) async {
    final all = await _hitRaw();
    final known = {for (final h in all) h.id};
    final fresh = <JobHit>[];
    for (final h in found) {
      if (known.add(h.id)) fresh.add(h);
    }
    if (fresh.isEmpty) return fresh;
    await _hitWrite([...all, ...fresh]);
    return fresh;
  }

  Future<void> setStatus(String id, JobHitStatus status) =>
      _update({id}, (h) => h.copyWith(status: status));

  Future<void> markNotified(Iterable<String> ids) =>
      _update(ids.toSet(), (h) => h.copyWith(notified: true));

  Future<void> _update(Set<String> ids, JobHit Function(JobHit) f) async {
    if (ids.isEmpty) return;
    final all = await _hitRaw();
    final now = DateTime.now();
    var changed = false;
    for (var i = 0; i < all.length; i++) {
      if (ids.contains(all[i].id)) {
        all[i] = f(all[i]).copyWith(updatedAt: now);
        changed = true;
      }
    }
    if (changed) await _hitWrite(all);
  }

  Future<int> mergeHitsFromCloud(List<JobHit> incoming) async {
    if (incoming.isEmpty) return 0;
    final before = await _hitRaw();
    final merged = mergeSeedRecords(
      local: before,
      seed: incoming,
      idOf: (h) => h.id,
      priority: SeedMergePriority.local,
      updatedAtOf: (h) => h.syncedAt,
    );
    await _hitWrite(merged);
    return ytDiffCount(
      [for (final h in before) h.toJson()],
      [for (final h in merged) h.toJson()],
    );
  }

  // ── 金鑰（只存本機）跟上次搜尋時間 ──

  Future<String> threadsToken() async =>
      (await _store.read(_threadsTokenKey)) ?? '';
  Future<String> telegramToken() async =>
      (await _store.read(_tgTokenKey)) ?? '';
  Future<String> telegramChatId() async =>
      (await _store.read(_tgChatKey)) ?? '';

  Future<void> saveCredentials({
    required String threadsToken,
    required String telegramToken,
    required String telegramChatId,
  }) async {
    Future<void> put(String k, String v) =>
        v.trim().isEmpty ? _store.remove(k) : _store.write(k, v.trim());
    await put(_threadsTokenKey, threadsToken);
    await put(_tgTokenKey, telegramToken);
    await put(_tgChatKey, telegramChatId);
  }

  Future<DateTime?> lastCheck() async {
    final raw = await _store.read(_lastCheckKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> saveLastCheck(DateTime t) =>
      _store.write(_lastCheckKey, t.toIso8601String());
}
