import 'dart:convert';

import '../../domain/models/book.dart';
import '../seed/seed_merge.dart';
import '../storage/key_value_store.dart';
import 'yt_tracker_repository.dart' show ytDiffCount;

/// 書櫃的書（2026-12-08）。五個分頁（格狀、木頭書櫃、時間軸、年度回顧、
/// 封面流）都讀這一份，整包 JSON 讀寫，刪除用墓碑標記，同步做法跟喝酒記錄一樣。
class BookRepository {
  BookRepository(this._store);

  static const _key = 'books.items.v1';

  final KeyValueStore _store;

  Future<List<Book>> _loadAllRaw() async {
    final raw = await _store.read(_key);
    if (raw == null) return <Book>[];
    return (jsonDecode(raw) as List)
        .cast<Map<String, dynamic>>()
        .map(Book.fromJson)
        .toList();
  }

  Future<void> _write(List<Book> all) =>
      _store.write(_key, jsonEncode([for (final b in all) b.toJson()]));

  /// 給畫面用：刪掉的濾掉。
  Future<List<Book>> loadAll() async =>
      (await _loadAllRaw()).where((b) => b.deletedAt == null).toList();

  /// 給同步用：連刪除標記都要看得到。
  Future<List<Book>> allForUpload() => _loadAllRaw();

  /// 新的 id（微秒時間戳）。
  static String newId() => DateTime.now().microsecondsSinceEpoch.toString();

  /// 新增或整本換掉（同 id），蓋上更新時間。
  Future<Book> save(Book book) async {
    final stamped = book.copyWith(updatedAt: DateTime.now());
    final all = await _loadAllRaw();
    final i = all.indexWhere((b) => b.id == book.id);
    if (i < 0) {
      all.add(stamped);
    } else {
      all[i] = stamped;
    }
    await _write(all);
    return stamped;
  }

  Future<void> delete(String id) async {
    final all = await _loadAllRaw();
    final i = all.indexWhere((b) => b.id == id);
    if (i < 0) return;
    final now = DateTime.now();
    all[i] = all[i].copyWith(updatedAt: now, deletedAt: now);
    await _write(all);
  }

  /// 把 R2 雲端抓下來的併回本機，回傳實際異動幾筆。
  Future<int> mergeFromCloud(List<Book> incoming) async {
    if (incoming.isEmpty) return 0;
    final before = await _loadAllRaw();
    final merged = mergeSeedRecords(
      local: before,
      seed: incoming,
      idOf: (b) => b.id,
      priority: SeedMergePriority.local,
      deletedAtOf: (b) => b.deletedAt,
      updatedAtOf: (b) => b.syncedAt,
    );
    await _write(merged);
    return ytDiffCount(
      [for (final b in before) b.toJson()],
      [for (final b in merged) b.toJson()],
    );
  }
}
