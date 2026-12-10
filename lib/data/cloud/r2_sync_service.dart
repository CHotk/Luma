import 'dart:convert';

import 'package:archive/archive.dart';
import 'dart:typed_data';

import '../../domain/models/diary_entry.dart';
import '../../domain/models/fitness.dart';
import '../repositories/diary_password_store.dart';
import '../repositories/home_card_order_store.dart';
import '../repositories/diary_repository.dart';
import '../../domain/models/sync_log_entry.dart';
import '../../domain/models/yt_tracker.dart';
import '../../domain/models/yt_video_watch.dart';
import '../repositories/yt_category_order_store.dart';
import '../repositories/yt_channel_log_store.dart';
import '../repositories/yt_tracker_repository.dart';
import '../repositories/yt_video_cache_store.dart';
import '../repositories/yt_video_watch_store.dart';
import '../services/youtube_api_service.dart';
import '../../shared/debug/app_log.dart';
import '../repositories/error_log_repository.dart';
import '../../domain/models/kana_exam.dart';
import '../../domain/models/kana_practice.dart';
import '../../domain/models/history.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/smoking_entry.dart';
import '../../domain/models/trade_entry.dart';
import '../repositories/debt_repository.dart';
import '../../domain/models/ledger.dart';
import '../../domain/models/i88.dart';
import '../repositories/i88_repository.dart';
import '../repositories/ledger_repository.dart';
import '../repositories/smoking_repository.dart';
import '../repositories/trade_repository.dart';
import '../../domain/models/drinking_entry.dart';
import '../repositories/drinking_repository.dart';
import '../../domain/models/book.dart';
import '../repositories/book_repository.dart';
import '../../domain/models/job_radar.dart';
import '../repositories/job_radar_repository.dart';
import '../repositories/fitness_repository.dart';
import '../repositories/history_repository.dart';
import '../repositories/kana_exam_repository.dart';
import '../repositories/kana_practice_repository.dart';
import '../repositories/sync_log_repository.dart';
import '../repositories/usdt_twd_rate_store.dart';
import '../repositories/nav_bar_prefs_store.dart';
import '../repositories/stamped_setting_store.dart';
import '../repositories/yt_display_prefs_store.dart';
import '../repositories/yt_playlist_store.dart';
import '../repositories/yt_video_rating_store.dart';
import '../repositories/yt_video_song_store.dart';
import '../repositories/music_store.dart';
import '../repositories/music_play_log_store.dart';
import '../repositories/music_event_log_store.dart';
import '../../domain/models/music.dart';
import '../storage/key_value_store.dart';
import 'r2_client.dart';

/// 「立即同步」跑到哪一步了，給畫面顯示用（見 `r2_sync_section.dart`
/// 的同步狀況卡）——不分功能共用同一組狀態，日記、健身都用得到。
enum SyncPhase { downloading, uploading }

/// 多裝置同步。第二階段（2026-09-23）：下載＋上傳都做了，刪除用墓碑
/// 標記（tombstone，見 [DiaryEntry.deletedAt] 的說明）不是物理刪除，
/// 避免刪掉的紀錄被下一次同步復活。日記做完之後健身也照這套模式加上
/// 去了（model 加 `deletedAt`／`updatedAt`、repository 加
/// `loadAllIncludingDeleted`、刪除改標記，見 `FitnessRepository` 的
/// 說明）——之後每加一個功能的同步，就在這個 class 上加一組對應的
/// `syncXxx`，不要另外開新檔案，同步邏輯要集中在一個地方找得到。
class R2SyncService {
  /// [_metaStore] 是選填的（2026-09-29 加）：用來記「這個 key 上次同步完
  /// 之後，本地內容的指紋跟雲端的 ETag」，下次同步先比對這兩個，兩邊都
  /// 沒變就整段跳過（見 [_syncRecords] 的說明）。不給（例如測試連線、
  /// 下載備份那兩個用途）就退回每次都整包做一輪的舊行為，不會出錯，
  /// 只是沒有這項加速。
  R2SyncService(this._client, [this._metaStore]);

  final R2Client _client;
  final KeyValueStore? _metaStore;

  /// 純粹判斷「內容有沒有變」用的指紋，不是拿來防碰撞的雜湊——夠快、
  /// 每次執行結果都一樣（不像 Dart 內建 `String.hashCode`，同一個字串在
  /// 不同次啟動可能算出不同值，沒辦法跨 session 比對）。FNV-1a 32 位元。
  static String _fingerprint(List<int> bytes) {
    var hash = 0x811c9dc5;
    for (final b in bytes) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16);
  }

  Future<({String localHash, String etag, String? rev})?> _readMeta(
    String key,
  ) async {
    final store = _metaStore;
    if (store == null) return null;
    final raw = await store.read('r2_sync.meta.$key');
    if (raw == null) return null;
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final hash = map['localHash'] as String?;
    final etag = map['etag'] as String?;
    if (hash == null || etag == null) return null;
    return (localHash: hash, etag: etag, rev: map['rev'] as String?);
  }

  /// [rev] 選填：本機那份資料自己的版本記號（目前只有 YT 影片快取有，見
  /// [YtVideoCacheStore.revision]），有記就不用每次重算指紋。
  Future<void> _writeMeta(
    String key,
    List<int> bodyBytes,
    String? etag, {
    String? rev,
  }) async {
    final store = _metaStore;
    // 拿不到 ETag（少數伺服器行為差異）就不記，下次退回照樣整包做一輪，
    // 不能拿 null 去跟下次的 null 誤判成「一樣」。
    if (store == null || etag == null) return;
    await store.write(
      'r2_sync.meta.$key',
      jsonEncode({
        'localHash': _fingerprint(bodyBytes),
        'etag': etag,
        'rev': ?rev,
      }),
    );
  }

  /// 這次同步前先問「本地跟雲端各自有沒有變過」：本地內容指紋跟上次記住
  /// 的一樣、雲端 ETag 也跟上次記住的一樣，代表兩邊自從上次同步完都沒人
  /// 動過，可以整段跳過，只花一次很輕的 `HEAD` 請求，不用整包 GET／PUT
  /// （2026-09-29 使用者要求：多裝置同步最常見的情境就是「兩邊都沒
  /// 動」，這種時候該幾乎是瞬間完成，不是跟真的有異動時一樣整包重傳）。
  Future<bool> _canSkip(
    String key,
    List<int> currentLocalBytes, {
    String? metaKey,
  }) async {
    final meta = await _readMeta(metaKey ?? key);
    if (meta == null || meta.localHash != _fingerprint(currentLocalBytes)) {
      return false;
    }
    final remoteEtag = await _client.headObject(key);
    return remoteEtag != null && remoteEtag == meta.etag;
  }

  /// 「測試連線」按下去實際做的事：R2 沒有專門的測試 API（見
  /// `r2_client.dart` 的 [R2Client] 說明），組合兩個真實請求：
  /// 1. `headBucket`：確認金鑰能讀、bucket 存在。
  /// 2. 寫一個小測試檔再馬上刪掉：確認寫入權限也沒問題——只驗證讀
  ///    的話，等真的同步時才會發現寫入權限設定錯了，不如現在先抓出來。
  Future<void> testConnection() async {
    await _client.headBucket();
    const testKey = '_lume_sync_test.json';
    final marker = utf8.encode(
      jsonEncode({'testedAt': DateTime.now().toIso8601String()}),
    );
    await _client.putObject(testKey, Uint8List.fromList(marker));
    await _client.deleteObject(testKey);
  }

  /// 「立即同步」按下去做的事：先下載合併，再上傳——順序很重要，
  /// 上傳前一定要先把雲端可能有的新資料併進本機，不然直接上傳會把
  /// 雲端才有、本機還沒同步到的東西覆蓋掉。
  ///
  /// 回傳下載、上傳兩邊「各自」的異動筆數（新增／被刪除／內容有變，
  /// 各算一筆），不是同一個數字——原本只回傳下載那邊的異動數，上傳
  /// 明明可能把好幾筆本地新增／編輯／刪除送上雲端，畫面卻顯示
  /// 「異動 0 筆」，不精確（2026-09-23 使用者要求分開算）。上傳異動數
  /// 是拿上傳前抓下來的雲端快照，跟即將上傳的本機內容比（[diaryDiffCount]
  /// ，跟下載那邊用同一套比對邏輯）——這樣才只算「本地這邊造成的
  /// 差異」，不會把剛從雲端合併進來、本來就沒變的部分也算進去。
  ///
  /// [onPhase] 選填，跑到下載／上傳那一步就會呼叫一次，給畫面顯示
  /// 「目前在下載還是上傳」用（見 `r2_sync_section.dart` 的同步狀況卡）。
  Future<({int downloaded, int uploaded})> syncDiary(
    DiaryRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) async {
    const key = 'diary.json';
    final beforeBytes = utf8.encode(
      jsonEncode([for (final e in await repo.allForUpload()) e.toJson()]),
    );
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    onPhase?.call(SyncPhase.downloading);
    final fetched = await _client.getObjectWithEtag(key);
    final cloudBefore = fetched.bytes == null
        ? <DiaryEntry>[]
        : (jsonDecode(utf8.decode(fetched.bytes!)) as List)
              .cast<Map<String, dynamic>>()
              .map(DiaryEntry.fromJson)
              .toList();
    final downloaded = cloudBefore.isEmpty
        ? 0
        : await repo.mergeFromCloud(cloudBefore);

    onPhase?.call(SyncPhase.uploading);
    final all = await repo.allForUpload();
    final uploaded = diaryDiffCount(cloudBefore, all);
    final body = utf8.encode(jsonEncode([for (final e in all) e.toJson()]));
    final etag = await _client.putObject(key, Uint8List.fromList(body));
    await _writeMeta(key, body, etag);

    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 日記密碼（2026-09-29 使用者要求）：單一設定值，不是清單型紀錄，
  /// 沒辦法用聯集合併——兩邊都有各自的密碼時，比 `updatedAt` 誰新，
  /// 新的蓋過舊的（一般「最後修改的裝置為準」邏輯，跟其他紀錄類同步
  /// 不同套路，見 [DiaryPasswordStore] 的說明）。
  Future<({int downloaded, int uploaded})> syncDiaryPassword(
    DiaryPasswordStore store,
  ) async {
    const key = 'diary_password.json';
    final local = await store.loadRecord();
    final beforeBytes = utf8.encode(jsonEncode(local.toJson()));
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    var finalRecord = local;
    var downloaded = 0;
    var uploaded = 0;
    if (fetched.bytes == null) {
      // 雲端還沒有這個檔案：第一次同步，本地這份（不管是預設值還是
      // 使用者早就改過的）就是要上傳的那份。
      uploaded = 1;
    } else {
      final cloud = DiaryPasswordRecord.fromJson(
        jsonDecode(utf8.decode(fetched.bytes!)) as Map<String, dynamic>,
      );
      if (cloud.updatedAt.isAfter(local.updatedAt)) {
        await store.saveRecord(cloud);
        finalRecord = cloud;
        downloaded = 1;
      } else if (local.updatedAt.isAfter(cloud.updatedAt)) {
        uploaded = 1;
      }
      // 兩邊時間戳一樣：本來就沒有異動，都不算。
    }
    final body = utf8.encode(jsonEncode(finalRecord.toJson()));
    final etag = await _client.putObject(key, Uint8List.fromList(body));
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 健身版的 [syncDiary]，邏輯完全對應（下載合併→上傳覆蓋、上傳／
  /// 下載異動筆數分開算、同一組 [SyncPhase] 回報進度），只是換成健身
  /// 的 model／repository／R2 物件 key（`fitness.json`，跟日記的
  /// `diary.json` 分開存，一個功能一個檔案，不要塞在同一份 JSON 裡）。
  Future<({int downloaded, int uploaded})> syncFitness(
    FitnessRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) async {
    const key = 'fitness.json';
    final beforeBytes = utf8.encode(
      jsonEncode([for (final e in await repo.allForUpload()) e.toJson()]),
    );
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    onPhase?.call(SyncPhase.downloading);
    final fetched = await _client.getObjectWithEtag(key);
    final cloudBefore = fetched.bytes == null
        ? <FitnessEntry>[]
        : (jsonDecode(utf8.decode(fetched.bytes!)) as List)
              .cast<Map<String, dynamic>>()
              .map(FitnessEntry.fromJson)
              .toList();
    final downloaded = cloudBefore.isEmpty
        ? 0
        : await repo.mergeFromCloud(cloudBefore);

    onPhase?.call(SyncPhase.uploading);
    final all = await repo.allForUpload();
    final uploaded = fitnessDiffCount(cloudBefore, all);
    final body = utf8.encode(jsonEncode([for (final e in all) e.toJson()]));
    final etag = await _client.putObject(key, Uint8List.fromList(body));
    await _writeMeta(key, body, etag);

    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// YT 頻道追蹤版的 [syncDiary]：分類跟頻道各一個 R2 檔
  /// （`yt_categories.json`／`yt_channels.json`），下載合併→上傳覆蓋，
  /// 回傳的筆數是分類＋頻道加總。
  Future<({int downloaded, int uploaded})> syncYtTracker(
    YtTrackerRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) async {
    // 分類、頻道是兩個各自獨立的 R2 檔，各自檢查能不能跳過——常見情況是
    // 頻道常常變動（新增／挖掘新頻道）但分類幾乎不動，沒理由分類那份
    // 沒事也整包重傳一次（2026-09-29 使用者要求加速）。
    const catKey = 'yt_categories.json';
    const chKey = 'yt_channels.json';
    final catBeforeBytes = utf8.encode(
      jsonEncode([
        for (final c in await repo.categoriesForUpload()) c.toJson(),
      ]),
    );
    final chBeforeBytes = utf8.encode(
      jsonEncode([for (final c in await repo.channelsForUpload()) c.toJson()]),
    );
    final catSkip = await _canSkip(catKey, catBeforeBytes);
    final chSkip = await _canSkip(chKey, chBeforeBytes);
    if (catSkip && chSkip) return (downloaded: 0, uploaded: 0);

    onPhase?.call(SyncPhase.downloading);
    var downloaded = 0;
    var cloudCategories = <YtCategory>[];
    if (!catSkip) {
      final fetched = await _client.getObjectWithEtag(catKey);
      cloudCategories = fetched.bytes == null
          ? <YtCategory>[]
          : (jsonDecode(utf8.decode(fetched.bytes!)) as List)
                .cast<Map<String, dynamic>>()
                .map(YtCategory.fromJson)
                .toList();
      downloaded += await repo.mergeCategoriesFromCloud(cloudCategories);
    }
    var cloudChannels = <YtChannel>[];
    if (!chSkip) {
      final fetched = await _client.getObjectWithEtag(chKey);
      cloudChannels = fetched.bytes == null
          ? <YtChannel>[]
          : (jsonDecode(utf8.decode(fetched.bytes!)) as List)
                .cast<Map<String, dynamic>>()
                .map(YtChannel.fromJson)
                .toList();
      downloaded += await repo.mergeChannelsFromCloud(cloudChannels);
    }

    onPhase?.call(SyncPhase.uploading);
    var uploaded = 0;
    if (!catSkip) {
      final categories = await repo.categoriesForUpload();
      uploaded += ytDiffCount(
        [for (final c in cloudCategories) c.toJson()],
        [for (final c in categories) c.toJson()],
      );
      final body = utf8.encode(
        jsonEncode([for (final c in categories) c.toJson()]),
      );
      final etag = await _client.putObject(catKey, Uint8List.fromList(body));
      await _writeMeta(catKey, body, etag);
    }
    if (!chSkip) {
      final channels = await repo.channelsForUpload();
      uploaded += ytDiffCount(
        [for (final c in cloudChannels) c.toJson()],
        [for (final c in channels) c.toJson()],
      );
      final body = utf8.encode(
        jsonEncode([for (final c in channels) c.toJson()]),
      );
      final etag = await _client.putObject(chKey, Uint8List.fromList(body));
      await _writeMeta(chKey, body, etag);
    }
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 英文／日文首頁卡片順序（2026-10-05 使用者要求：可以自己排、要能
  /// 多裝置同步）。跟 [syncYtCategoryOrder] 同一套：單一設定值，比
  /// updatedAt，新的贏；英文、日文各一個雲端檔（[HomeCardOrderStore.cloudKey]）。
  Future<({int downloaded, int uploaded})> syncHomeCardOrder(
    HomeCardOrderStore store,
  ) async {
    final key = store.cloudKey;
    final local = await store.loadRecord();
    final beforeBytes = utf8.encode(jsonEncode(local?.toJson()));
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    if (fetched.bytes == null) {
      // 雲端還沒有：這台排過就上傳，沒排過就什麼都不做。
      if (local == null) return (downloaded: 0, uploaded: 0);
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }

    final cloud = HomeCardOrderRecord.fromJson(
      jsonDecode(utf8.decode(fetched.bytes!)) as Map<String, dynamic>,
    );
    if (local == null || cloud.updatedAt.isAfter(local.updatedAt)) {
      await store.saveRecord(cloud);
      final body = utf8.encode(jsonEncode(cloud.toJson()));
      await _writeMeta(key, body, fetched.etag);
      return (downloaded: 1, uploaded: 0);
    }
    if (local.updatedAt.isAfter(cloud.updatedAt)) {
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }
    final body = utf8.encode(jsonEncode(local.toJson()));
    await _writeMeta(key, body, fetched.etag);
    return (downloaded: 0, uploaded: 0);
  }

  /// YT 分類顯示順序（2026-09-30 使用者回報：A 裝置調完順序、按同步，
  /// 換 B 裝置同步卻看不到——原本這個設定只存本機，從沒接進同步）。
  /// 單一設定值，不是清單型紀錄，跟 [syncDiaryPassword] 同一套「比
  /// updatedAt 新舊，新的贏」做法。
  Future<({int downloaded, int uploaded})> syncYtCategoryOrder(
    YtCategoryOrderStore store,
  ) async {
    const key = 'yt_category_order.json';
    final local = await store.loadRecord();
    final beforeBytes = utf8.encode(jsonEncode(local?.toJson()));
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    if (fetched.bytes == null) {
      // 雲端還沒有這個檔案：這台裝置如果有設定過順序，就是第一次要
      // 上傳的那份；沒設定過就什麼都不用做。
      if (local == null) return (downloaded: 0, uploaded: 0);
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }

    final cloud = YtCategoryOrderRecord.fromJson(
      jsonDecode(utf8.decode(fetched.bytes!)) as Map<String, dynamic>,
    );
    // 這台裝置從沒設定過、或雲端比較新：拉下來用。
    if (local == null || cloud.updatedAt.isAfter(local.updatedAt)) {
      await store.saveRecord(cloud);
      final body = utf8.encode(jsonEncode(cloud.toJson()));
      await _writeMeta(key, body, fetched.etag);
      return (downloaded: 1, uploaded: 0);
    }
    if (local.updatedAt.isAfter(cloud.updatedAt)) {
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }
    // 時間戳一樣：本來就沒有異動。
    final body = utf8.encode(jsonEncode(local.toJson()));
    await _writeMeta(key, body, fetched.etag);
    return (downloaded: 0, uploaded: 0);
  }

  /// YT 上傳頻率圖用的歷史影片快取也同步（2026-09-24 使用者要求：資料
  /// 都該可同步）。一個頻道一個 R2 檔（`yt_video_cache/<頻道id>.json`，
  /// 內容 `{fetchedAt, videos}`），不塞成一份大檔，每次只動有變的頻道。
  /// 下載聯集合併→本機比雲端多東西才上傳。回傳影片部數（不是頻道數）。
  ///
  /// 頻道之間互不相關，原本一個一個 `await`（30 個頻道＝30 次序列網路
  /// 往返，光這段就要跑到十幾秒），改成分批平行處理（2026-09-29 使用者
  /// 要求加速）——[_channelSyncConcurrency] 限制同時處理幾個頻道，不是
  /// 全部一次丟出去：瀏覽器對同網域的併發連線本來就有上限（通常 6），
  /// 開太多批次反而互相排隊，一樣沒有變快。
  ///
  /// 2026-10-15 再加速（使用者要求）：
  /// - 雲端：先列一次 `yt_video_cache/` 底下全部檔案的 ETag
  ///   （[R2Client.listEtags]），不再每個頻道各問一次 HEAD。列不到就退回
  ///   一個一個問。
  /// - 本機：看 [YtVideoCacheStore.revision]，跟上次同步完一樣就是沒動過，
  ///   不用把整份影片讀出來算指紋。
  /// - 同時處理的頻道 6 → 12（R2 走 HTTP/2，一條連線就能同時跑很多個）。
  static const _channelSyncConcurrency = 12;

  Future<({int downloaded, int uploaded})> syncYtVideoCache(
    YtVideoCacheStore cache,
    List<YtChannel> channels,
  ) async {
    var downloaded = 0;
    var uploaded = 0;
    Map<String, String>? cloudEtags;
    try {
      cloudEtags = await _client.listEtags('yt_video_cache/');
    } catch (_) {
      // 列不到就一個一個問，慢一點但結果一樣。
    }
    for (var i = 0; i < channels.length; i += _channelSyncConcurrency) {
      final batch = channels.skip(i).take(_channelSyncConcurrency);
      final results = await Future.wait(
        batch.map(
          (c) => _syncOneChannelVideoCache(cache, c, cloudEtags: cloudEtags),
        ),
      );
      for (final r in results) {
        downloaded += r.downloaded;
        uploaded += r.uploaded;
      }
    }
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 這份影片快取的內容（上傳、算指紋都用這個格式）。
  Future<List<int>> _videoCacheBytes(
    YtVideoCacheStore cache,
    String channelId,
  ) async {
    final videos = await cache.load(channelId);
    final at = await cache.lastFetchedAt(channelId);
    final resume = await cache.loadResume(channelId);
    return utf8.encode(
      jsonEncode({
        'fetchedAt': at?.toIso8601String(),
        'resume': resume?.toJson(),
        'videos': [for (final v in videos) v.toJson()],
      }),
    );
  }

  /// 兩邊都沒動過，可以整個跳過嗎？[cloudEtags] 是先列好的雲端清單
  /// （null＝沒列到，改成問一次 HEAD）。
  Future<bool> _canSkipVideoCache(
    YtVideoCacheStore cache,
    String channelId,
    String key,
    Map<String, String>? cloudEtags,
  ) async {
    final meta = await _readMeta(key);
    if (meta == null) return false;
    final rev = await cache.revision(channelId);
    var localSame = meta.rev == rev;
    if (!localSame && meta.rev == null) {
      // 加速之前記的（還沒有版本記號）：照舊算一次指紋，對得上就補記號，
      // 下次起就不用再算。
      final bytes = await _videoCacheBytes(cache, channelId);
      localSame = meta.localHash == _fingerprint(bytes);
      if (localSame && await cache.revision(channelId) == rev) {
        await _writeMeta(key, bytes, meta.etag, rev: rev);
      }
    }
    if (!localSame) return false;
    final remote = cloudEtags != null
        ? cloudEtags[key]
        : await _client.headObject(key);
    return remote != null && remote == meta.etag;
  }

  Future<({int downloaded, int uploaded})> _syncOneChannelVideoCache(
    YtVideoCacheStore cache,
    YtChannel channel, {
    Map<String, String>? cloudEtags,
  }) async {
    final key = 'yt_video_cache/${channel.id}.json';
    if (await _canSkipVideoCache(cache, channel.id, key, cloudEtags)) {
      return (downloaded: 0, uploaded: 0);
    }

    final fetched = await _client.getObjectWithEtag(key);
    final bytes = fetched.bytes;
    var downloaded = 0;
    var cloudVideos = <YoutubeVideo>[];
    DateTime? cloudAt;
    var cloudResumeOffset = -1;
    if (bytes != null) {
      final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      cloudAt = DateTime.tryParse(decoded['fetchedAt'] as String? ?? '');
      cloudVideos = (decoded['videos'] as List)
          .cast<Map<String, dynamic>>()
          .map(YoutubeVideo.fromJson)
          .toList();
      final resumeJson = decoded['resume'];
      if (resumeJson is Map<String, dynamic>) {
        cloudResumeOffset = YtResume.fromJson(resumeJson).offset;
      }
      downloaded += await cache.mergeFromCloud(
        channel.id,
        cloudVideos,
        cloudAt,
        cloudResume: resumeJson is Map<String, dynamic>
            ? YtResume.fromJson(resumeJson)
            : null,
      );
    }

    // 先記版本記號再讀內容：讀完之後才有人改（背景還在抓影片），記號
    // 就會跟這次記的不一樣，下次照樣會同步到。
    final rev = await cache.revision(channel.id);
    final local = await cache.load(channel.id);
    if (local.isEmpty) return (downloaded: downloaded, uploaded: 0);
    final localAt = await cache.lastFetchedAt(channel.id);
    final cloudById = {for (final v in cloudVideos) v.videoId: v};
    final diff = [
      for (final v in local)
        if (cloudById[v.videoId] == null ||
            (cloudById[v.videoId]!.duration == null && v.duration != null))
          v,
    ];
    final localResume = await cache.loadResume(channel.id);
    final needsUpload =
        bytes == null ||
        diff.isNotEmpty ||
        localAt != cloudAt ||
        (localResume != null && localResume.offset > cloudResumeOffset);
    if (!needsUpload) {
      // 沒有要上傳，代表本地跟雲端這次抓下來的內容一致——把這份記下來，
      // 下次同一台裝置再同步、雲端 ETag 沒變的話就能直接跳過。
      await _writeMeta(key, bytes, fetched.etag, rev: rev);
      return (downloaded: downloaded, uploaded: 0);
    }
    final body = utf8.encode(
      jsonEncode({
        'fetchedAt': localAt?.toIso8601String(),
        'resume': localResume?.toJson(),
        'videos': [for (final v in local) v.toJson()],
      }),
    );
    final etag = await _client.putObject(key, Uint8List.fromList(body));
    await _writeMeta(key, body, etag, rev: rev);
    return (downloaded: downloaded, uploaded: diff.length);
  }

  /// 影片「看過了」記錄（2026-09-29 使用者要求）：整份是一個
  /// videoId→記錄的 map，不是清單，沒辦法套用 [_syncRecords] 那套（它是
  /// 給「清單型」紀錄用的）。合併邏輯本身在 [YtVideoWatchStore.mergeFromCloud]
  /// （取極值，重複同步結果一致），這裡只負責抓雲端／算異動筆數／上傳。
  Future<({int downloaded, int uploaded})> syncYtVideoWatch(
    YtVideoWatchStore store,
  ) async {
    const key = 'yt_video_watch.json';
    final beforeAll = await store.loadAll();
    final beforeBytes = utf8.encode(
      jsonEncode(beforeAll.map((k, v) => MapEntry(k, v.toJson()))),
    );
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    var cloud = <String, YtVideoWatchRecord>{};
    if (fetched.bytes != null) {
      final decoded =
          jsonDecode(utf8.decode(fetched.bytes!)) as Map<String, dynamic>;
      cloud = decoded.map(
        (k, v) =>
            MapEntry(k, YtVideoWatchRecord.fromJson(v as Map<String, dynamic>)),
      );
    }
    final downloaded = await store.mergeFromCloud(cloud);

    final all = await store.loadAll();
    // 每支影片存的是時間戳清單（只增不改），本地筆數比雲端原本的多，
    // 代表這支影片有新的點開事件要上傳。
    final uploaded = all.entries
        .where(
          (e) => (cloud[e.key]?.openedAt.length ?? 0) < e.value.openedAt.length,
        )
        .length;
    final body = utf8.encode(
      jsonEncode(all.map((k, v) => MapEntry(k, v.toJson()))),
    );
    final etag = await _client.putObject(key, Uint8List.fromList(body));
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 頻道紀錄（2026-10-06）：只增不改的事件清單，兩邊依 id 取聯集。
  Future<({int downloaded, int uploaded})> syncYtChannelLog(
    YtChannelLogStore store,
  ) async {
    const key = 'yt_channel_log.json';
    final before = await store.loadAll();
    final beforeBytes = utf8.encode(
      jsonEncode([for (final e in before) e.toJson()]),
    );
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    final cloud = fetched.bytes == null
        ? <YtChannelEvent>[]
        : (jsonDecode(utf8.decode(fetched.bytes!)) as List)
              .cast<Map<String, dynamic>>()
              .map(YtChannelEvent.tryFromJson)
              .whereType<YtChannelEvent>()
              .toList();
    final downloaded = await store.mergeFromCloud(cloud);

    final all = await store.loadAll();
    final cloudIds = {for (final e in cloud) e.id};
    final uploaded = all.where((e) => !cloudIds.contains(e.id)).length;
    final body = utf8.encode(jsonEncode([for (final e in all) e.toJson()]));
    final etag = await _client.putObject(key, Uint8List.fromList(body));
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 「下載合併→上傳覆蓋」的通用做法，給五十音練習／考試共用（日記、
  /// 健身、YT 是先寫的，各有自己一份幾乎一樣的邏輯，沒動它們）。
  Future<({int downloaded, int uploaded})> _syncRecords<T>({
    required String key,
    required T Function(Map<String, dynamic>) fromJson,
    required Map<String, dynamic> Function(T) toJson,
    required Future<int> Function(List<T>) mergeFromCloud,
    required Future<List<T>> Function() allForUpload,
    void Function(SyncPhase phase)? onPhase,
  }) async {
    final beforeBytes = utf8.encode(
      jsonEncode([for (final e in await allForUpload()) toJson(e)]),
    );
    if (await _canSkip(key, beforeBytes)) {
      return (downloaded: 0, uploaded: 0);
    }

    onPhase?.call(SyncPhase.downloading);
    final fetched = await _client.getObjectWithEtag(key);
    final bytes = fetched.bytes;
    final cloudBefore = bytes == null
        ? <T>[]
        : (jsonDecode(utf8.decode(bytes)) as List)
              .cast<Map<String, dynamic>>()
              .map(fromJson)
              .toList();
    final downloaded = cloudBefore.isEmpty
        ? 0
        : await mergeFromCloud(cloudBefore);

    onPhase?.call(SyncPhase.uploading);
    final all = await allForUpload();
    final uploaded = ytDiffCount(
      [for (final e in cloudBefore) toJson(e)],
      [for (final e in all) toJson(e)],
    );
    final body = utf8.encode(jsonEncode([for (final e in all) toJson(e)]));
    final etag = await _client.putObject(key, Uint8List.fromList(body));
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 英文單字作答紀錄（2026-09-24）。作答紀錄只增不改，所以不需要墓碑，
  /// 合併是聯集（見 [HistoryRepository.mergeFromCloud]）；每輪摘要一起放
  /// 在同一個檔案 `english_history.json`（`{entries, rounds}`）。單字本身
  /// 的資料是打包進 App 的，沒有使用者編輯，不用同步；對錯次數從紀錄現算。
  Future<({int downloaded, int uploaded})> syncEnglishHistory(
    HistoryRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) async {
    const key = 'english_history.json';
    final beforeAll = await repo.allForUpload();
    final beforeBytes = utf8.encode(
      jsonEncode({
        'entries': [for (final e in beforeAll.entries) e.toJson()],
        'rounds': [for (final r in beforeAll.rounds) r.toJson()],
      }),
    );
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    onPhase?.call(SyncPhase.downloading);
    final fetched = await _client.getObjectWithEtag(key);
    final bytes = fetched.bytes;
    var cloudEntries = <HistoryEntry>[];
    var cloudRounds = <RoundLog>[];
    if (bytes != null) {
      final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      cloudEntries = (decoded['entries'] as List)
          .cast<Map<String, dynamic>>()
          .map(HistoryEntry.fromJson)
          .toList();
      cloudRounds = (decoded['rounds'] as List)
          .cast<Map<String, dynamic>>()
          .map(RoundLog.fromJson)
          .toList();
    }
    final downloaded = bytes == null
        ? 0
        : await repo.mergeFromCloud(cloudEntries, cloudRounds);

    onPhase?.call(SyncPhase.uploading);
    final all = await repo.allForUpload();
    final cloudPrints = {
      for (final e in cloudEntries) HistoryRepository.fingerprint(e),
    };
    final cloudRoundsByAt = {for (final r in cloudRounds) r.at: r};
    final uploaded =
        all.entries
            .where(
              (e) => !cloudPrints.contains(HistoryRepository.fingerprint(e)),
            )
            .length +
        all.rounds.where((r) {
          final c = cloudRoundsByAt[r.at];
          return c == null || c.seconds != r.seconds || c.total != r.total;
        }).length;
    final body = utf8.encode(
      jsonEncode({
        'entries': [for (final e in all.entries) e.toJson()],
        'rounds': [for (final r in all.rounds) r.toJson()],
      }),
    );
    final etag = await _client.putObject(key, Uint8List.fromList(body));
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 五十音手寫練習紀錄（`kana_practice.json`）。
  Future<({int downloaded, int uploaded})> syncKanaPractice(
    KanaPracticeRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) => _syncRecords<KanaPracticeEntry>(
    key: 'kana_practice.json',
    fromJson: KanaPracticeEntry.fromJson,
    toJson: (e) => e.toJson(),
    mergeFromCloud: repo.mergeFromCloud,
    allForUpload: repo.allForUpload,
    onPhase: onPhase,
  );

  /// USDT 換台幣匯率（`usdt_twd_rate.json`，2026-10-10 使用者要求跨裝置
  /// 同步）。跟首頁功能順序同一套：比改的時間，後改的贏；兩邊都沒設定
  /// 過就什麼都不做。
  Future<({int downloaded, int uploaded})> syncUsdtTwdRate(
    UsdtTwdRateStore store,
  ) async {
    const key = UsdtTwdRateStore.cloudKey;
    final local = await store.loadRecord();
    final beforeBytes = utf8.encode(jsonEncode(local?.toJson()));
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    if (fetched.bytes == null) {
      if (local == null) return (downloaded: 0, uploaded: 0);
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }

    final cloud = UsdtTwdRateRecord.fromJson(
      jsonDecode(utf8.decode(fetched.bytes!)) as Map<String, dynamic>,
    );
    if (local == null || cloud.updatedAt.isAfter(local.updatedAt)) {
      await store.saveRecord(cloud);
      final body = utf8.encode(jsonEncode(cloud.toJson()));
      await _writeMeta(key, body, fetched.etag);
      return (downloaded: 1, uploaded: 0);
    }
    if (local.updatedAt.isAfter(cloud.updatedAt)) {
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }
    final body = utf8.encode(jsonEncode(local.toJson()));
    await _writeMeta(key, body, fetched.etag);
    return (downloaded: 0, uploaded: 0);
  }

  /// YT 顯示設定（`yt_display_prefs.json`，2026-10-12 使用者要求設定也要
  /// 跨裝置同步）。跟 USDT 匯率同一套：整組比改的時間，後改的贏；兩邊
  /// 都沒設定過就什麼都不做。
  Future<({int downloaded, int uploaded})> syncYtDisplayPrefs(
    YtDisplayPrefsStore store,
  ) async {
    const key = YtDisplayPrefsStore.cloudKey;
    final local = await store.loadRecord();
    final beforeBytes = utf8.encode(jsonEncode(local?.toJson()));
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    if (fetched.bytes == null) {
      if (local == null) return (downloaded: 0, uploaded: 0);
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }

    final cloud = YtDisplayPrefs.fromJson(
      jsonDecode(utf8.decode(fetched.bytes!)) as Map<String, dynamic>,
    );
    if (local == null || cloud.updatedAt.isAfter(local.updatedAt)) {
      await store.saveRecord(cloud);
      final body = utf8.encode(jsonEncode(cloud.toJson()));
      await _writeMeta(key, body, fetched.etag);
      return (downloaded: 1, uploaded: 0);
    }
    if (local.updatedAt.isAfter(cloud.updatedAt)) {
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }
    final body = utf8.encode(jsonEncode(local.toJson()));
    await _writeMeta(key, body, fetched.etag);
    return (downloaded: 0, uploaded: 0);
  }

  /// 底部分頁列設定（2026-10-14），跟 [syncYtDisplayPrefs] 同一套：整組
  /// 一筆，比改的時間，後改的贏。
  Future<({int downloaded, int uploaded})> syncNavBarPrefs(
    NavBarPrefsStore store,
  ) async {
    const key = NavBarPrefsStore.cloudKey;
    final local = await store.loadRecord();
    final beforeBytes = utf8.encode(jsonEncode(local?.toJson()));
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    if (fetched.bytes == null) {
      if (local == null) return (downloaded: 0, uploaded: 0);
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }

    final cloud = NavBarPrefs.fromJson(
      jsonDecode(utf8.decode(fetched.bytes!)) as Map<String, dynamic>,
    );
    if (local == null || cloud.updatedAt.isAfter(local.updatedAt)) {
      await store.saveRecord(cloud);
      final body = utf8.encode(jsonEncode(cloud.toJson()));
      await _writeMeta(key, body, fetched.etag);
      return (downloaded: 1, uploaded: 0);
    }
    if (local.updatedAt.isAfter(cloud.updatedAt)) {
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }
    final body = utf8.encode(jsonEncode(local.toJson()));
    await _writeMeta(key, body, fetched.etag);
    return (downloaded: 0, uploaded: 0);
  }

  /// 只有一個值的設定（2026-10-15 使用者要求舊的本機設定也要同步：點影片
  /// 時、播放器樣式、訂閱人數更新頻率、日文進度圈、首頁樣式、最近搜尋）。
  /// 跟 [syncYtDisplayPrefs] 同一套：比改的時間，後改的贏；兩邊都沒設定過
  /// 就什麼都不做。
  Future<({int downloaded, int uploaded})> syncStampedSetting(
    StampedSettingStore store,
  ) async {
    final key = store.cloudKey;
    final local = await store.loadRecord();
    final beforeBytes = utf8.encode(jsonEncode(local?.toJson()));
    if (await _canSkip(key, beforeBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    final cloud = fetched.bytes == null
        ? null
        : StampedSetting.fromJson(jsonDecode(utf8.decode(fetched.bytes!)));
    if (cloud == null) {
      if (local == null) return (downloaded: 0, uploaded: 0);
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }
    if (local == null || cloud.updatedAt.isAfter(local.updatedAt)) {
      await store.saveRecord(cloud);
      final body = utf8.encode(jsonEncode(cloud.toJson()));
      await _writeMeta(key, body, fetched.etag);
      return (downloaded: 1, uploaded: 0);
    }
    if (local.updatedAt.isAfter(cloud.updatedAt)) {
      final body = utf8.encode(jsonEncode(local.toJson()));
      final etag = await _client.putObject(key, Uint8List.fromList(body));
      await _writeMeta(key, body, etag);
      return (downloaded: 0, uploaded: 1);
    }
    final body = utf8.encode(jsonEncode(local.toJson()));
    await _writeMeta(key, body, fetched.etag);
    return (downloaded: 0, uploaded: 0);
  }

  /// 音樂功能（2026-10-19）：整份一個檔，一筆一筆比改的時間，後改的贏
  /// （刪掉的留墓碑，見 [MusicData.merge]）。
  Future<({int downloaded, int uploaded})> syncMusic(MusicStore store) async {
    const key = MusicStore.cloudKey;
    List<int> encode(MusicData d) => utf8.encode(jsonEncode(d.toJson()));
    // 「上次同步後兩邊都沒變就跳過」的紀錄換一個名字（2026-10-20）：修了「時間相同、
    // 內容不同」的合併規則後，要讓每台裝置都真的重新比一次，不然手機會一直跳過。
    const metaKey = '$key#3'; // #3：2026-10-21 歌手加了性別、大頭貼圓框，舊版會讀掉，換名字讓每台重新比一次
    if (await _canSkip(key, encode(await store.load()), metaKey: metaKey)) {
      return (downloaded: 0, uploaded: 0);
    }
    final fetched = await _client.getObjectWithEtag(key);
    final cloud = fetched.bytes == null
        ? MusicData.empty
        : MusicData.fromJson(
            jsonDecode(utf8.decode(fetched.bytes!)) as Map<String, dynamic>,
          );
    // 下載完才讀本機（2026-10-20 審查找到的 bug）：原本是下載前讀，等網路
    // 那幾秒裡改的東西（改歌手大頭貼、加歌…）合併時不在裡面，存回去就被
    // 蓋掉、也不會上傳。現在讀完馬上合併、存檔，中間不再等網路。
    final local = await store.load();
    final merged = MusicData.merge(local, cloud);
    final downloaded = local.newerIn(merged);
    final uploaded = cloud.newerIn(merged);
    if (downloaded > 0) await store.save(merged);
    final body = encode(merged);
    var etag = fetched.etag;
    if (uploaded > 0) {
      etag = await _client.putObject(key, Uint8List.fromList(body));
    }
    await _writeMeta(metaKey, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 音樂的播放紀錄（2026-10-19）：聯集，紀錄只會變多。
  Future<({int downloaded, int uploaded})> syncMusicPlayLog(
    MusicPlayLogStore store,
  ) async {
    const key = MusicPlayLogStore.cloudKey;
    if (await _canSkip(
      key,
      utf8.encode(MusicPlayLogStore.encode(await store.load())),
    )) {
      return (downloaded: 0, uploaded: 0);
    }
    final fetched = await _client.getObjectWithEtag(key);
    final cloud = fetched.bytes == null
        ? <String, List<MusicPlay>>{}
        : MusicPlayLogStore.decode(utf8.decode(fetched.bytes!));
    // 下載完才讀本機：同步那幾秒裡剛播的歌才不會被蓋掉（見 [syncMusic]）。
    final local = await store.load();
    final merged = MusicPlayLogStore.merge(local, cloud);
    final total = MusicPlayLogStore.count(merged);
    final downloaded = total - MusicPlayLogStore.count(local);
    final uploaded = total - MusicPlayLogStore.count(cloud);
    if (downloaded > 0) await store.save(merged);
    final body = utf8.encode(MusicPlayLogStore.encode(merged));
    var etag = fetched.etag;
    if (uploaded > 0) {
      etag = await _client.putObject(key, Uint8List.fromList(body));
    }
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 音樂的異動紀錄（2026-10-19）：聯集，紀錄只會變多。
  Future<({int downloaded, int uploaded})> syncMusicEventLog(
    MusicEventLogStore store,
  ) async {
    const key = MusicEventLogStore.cloudKey;
    if (await _canSkip(
      key,
      utf8.encode(MusicEventLogStore.encode(await store.load())),
    )) {
      return (downloaded: 0, uploaded: 0);
    }
    final fetched = await _client.getObjectWithEtag(key);
    final cloud = fetched.bytes == null
        ? <MusicEvent>[]
        : MusicEventLogStore.decode(utf8.decode(fetched.bytes!));
    // 下載完才讀本機（見 [syncMusic]）。
    final local = await store.load();
    final merged = MusicEventLogStore.merge(local, cloud);
    final downloaded = merged.length - local.length;
    final uploaded = merged.length - cloud.length;
    if (downloaded > 0) await store.save(merged);
    final body = utf8.encode(MusicEventLogStore.encode(merged));
    var etag = fetched.etag;
    if (uploaded > 0) {
      etag = await _client.putObject(key, Uint8List.fromList(body));
    }
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 音樂分類標成「歌曲」的影片（2026-10-16）：一部一部比改的時間，後改
  /// 的贏（取消標記也帶時間，見 [YtVideoSongStore]）。
  Future<({int downloaded, int uploaded})> syncYtVideoSongs(
    YtVideoSongStore store,
  ) async {
    const key = YtVideoSongStore.cloudKey;
    final local = await store.loadRecords();
    final localBytes = utf8.encode(YtVideoSongStore.encode(local));
    if (await _canSkip(key, localBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    final cloud = fetched.bytes == null
        ? <String, ({bool song, DateTime at})>{}
        : YtVideoSongStore.decode(utf8.decode(fetched.bytes!));
    final merged = YtVideoSongStore.merge(local, cloud);
    int changedFrom(Map<String, ({bool song, DateTime at})> side) =>
        merged.entries.where((e) => side[e.key]?.at != e.value.at).length;
    final downloaded = changedFrom(local);
    final uploaded = changedFrom(cloud);
    if (downloaded > 0) await store.saveRecords(merged);
    final body = utf8.encode(YtVideoSongStore.encode(merged));
    var etag = fetched.etag;
    if (uploaded > 0) {
      etag = await _client.putObject(key, Uint8List.fromList(body));
    }
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 幣圈影片的準度評價（2026-11-11）：一部一部比改的時間，後改的贏
  /// （清掉的留墓碑，見 [YtVideoRatingStore]）。
  Future<({int downloaded, int uploaded})> syncYtVideoRatings(
    YtVideoRatingStore store,
  ) async {
    const key = YtVideoRatingStore.cloudKey;
    final local = await store.loadAll();
    final localBytes = utf8.encode(YtVideoRatingStore.encode(local));
    if (await _canSkip(key, localBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    final cloud = fetched.bytes == null
        ? <String, YtVideoRating>{}
        : YtVideoRatingStore.decode(utf8.decode(fetched.bytes!));
    final merged = YtVideoRatingStore.merge(local, cloud);
    int changedFrom(Map<String, YtVideoRating> side) =>
        merged.entries.where((e) => side[e.key]?.at != e.value.at).length;
    final downloaded = changedFrom(local);
    final uploaded = changedFrom(cloud);
    if (downloaded > 0) await store.saveAll(merged);
    final body = utf8.encode(YtVideoRatingStore.encode(merged));
    var etag = fetched.etag;
    if (uploaded > 0) {
      etag = await _client.putObject(key, Uint8List.fromList(body));
    }
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// YT 播放清單（2026-10-14）：一份一份比改的時間，後改的贏；刪掉的
  /// 留墓碑一起傳（見 [YtPlaylistStore.merge]）。
  Future<({int downloaded, int uploaded})> syncYtPlaylists(
    YtPlaylistStore store,
  ) async {
    const key = YtPlaylistStore.cloudKey;
    List<int> encode(List<YtPlaylist> list) =>
        utf8.encode(jsonEncode([for (final p in list) p.toJson()]));
    final local = await store.loadAll();
    final localBytes = encode(local);
    if (await _canSkip(key, localBytes)) return (downloaded: 0, uploaded: 0);

    final fetched = await _client.getObjectWithEtag(key);
    final cloud = fetched.bytes == null
        ? <YtPlaylist>[]
        : [
            for (final p in jsonDecode(utf8.decode(fetched.bytes!)) as List)
              YtPlaylist.fromJson(p as Map<String, dynamic>),
          ];
    final merged = YtPlaylistStore.merge(local, cloud);
    int changedFrom(List<YtPlaylist> side) {
      final byId = {for (final p in side) p.id: p.updatedAt};
      return merged.where((p) => byId[p.id] != p.updatedAt).length;
    }

    final downloaded = changedFrom(local);
    final uploaded = changedFrom(cloud);
    if (downloaded > 0) await store.saveAll(merged);
    final body = encode(merged);
    var etag = fetched.etag;
    if (uploaded > 0) {
      etag = await _client.putObject(key, Uint8List.fromList(body));
    }
    await _writeMeta(key, body, etag);
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 已移除功能留在雲端的檔案（看盤次數的 `crypto_watch.json`，2026-10-10
  /// 使用者要求舊資料也刪）。每台裝置成功刪過一次就記下來，之後同步不再
  /// 多打這個請求；R2 對不存在的檔案也回成功，兩台都刪一次沒關係。
  Future<void> deleteRetiredCloudFiles() async {
    const done = 'r2_sync.retired_deleted.crypto_watch.json';
    final store = _metaStore;
    if (store != null && await store.read(done) != null) return;
    await _client.deleteObject('crypto_watch.json');
    await store?.remove('r2_sync.meta.crypto_watch.json');
    await store?.write(done, DateTime.now().toIso8601String());
  }

  /// 交易&自律的每一單（`trades.json`）跟每月月初資金
  /// （`trade_capital.json`），兩個檔各自比對、各自跳過，筆數加總回報。
  Future<({int downloaded, int uploaded})> syncTrades(
    TradeRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) async {
    final trades = await _syncRecords<TradeEntry>(
      key: 'trades.json',
      fromJson: TradeEntry.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeFromCloud,
      allForUpload: repo.allForUpload,
      onPhase: onPhase,
    );
    final capital = await _syncRecords<TradeMonthCapital>(
      key: 'trade_capital.json',
      fromJson: TradeMonthCapital.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeCapitalFromCloud,
      allForUpload: repo.capitalForUpload,
    );
    return (
      downloaded: trades.downloaded + capital.downloaded,
      uploaded: trades.uploaded + capital.uploaded,
    );
  }

  /// 抽菸記錄（`smoking.json`），各自獨立一份，不跟其他紀錄共用。
  Future<({int downloaded, int uploaded})> syncSmoking(
    SmokingRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) => _syncRecords<SmokingEntry>(
    key: 'smoking.json',
    fromJson: SmokingEntry.fromJson,
    toJson: (e) => e.toJson(),
    mergeFromCloud: repo.mergeFromCloud,
    allForUpload: repo.allForUpload,
    onPhase: onPhase,
  );

  /// 負債每月還款表：債務（`debts.json`）、繳款紀錄（`debt_payments.json`）、
  /// 設定（`debt_settings.json`，月收入）三個檔各自比對、各自跳過，筆數加總。
  Future<({int downloaded, int uploaded})> syncDebts(
    DebtRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) async {
    final debts = await _syncRecords<Debt>(
      key: 'debts.json',
      fromJson: Debt.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeDebtsFromCloud,
      allForUpload: repo.debtsForUpload,
      onPhase: onPhase,
    );
    final pays = await _syncRecords<DebtPayment>(
      key: 'debt_payments.json',
      fromJson: DebtPayment.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergePaymentsFromCloud,
      allForUpload: repo.paymentsForUpload,
    );
    final settings = await _syncRecords<DebtSetting>(
      key: 'debt_settings.json',
      fromJson: DebtSetting.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeSettingsFromCloud,
      allForUpload: repo.settingsForUpload,
    );
    return (
      downloaded: debts.downloaded + pays.downloaded + settings.downloaded,
      uploaded: debts.uploaded + pays.uploaded + settings.uploaded,
    );
  }

  /// i88（2026-11-03）：紀錄（`i88_entries.json`）、每月目標（`i88_settings.json`）。
  Future<({int downloaded, int uploaded})> syncI88(
    I88Repository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) async {
    final entries = await _syncRecords<I88Entry>(
      key: 'i88_entries.json',
      fromJson: I88Entry.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeEntriesFromCloud,
      allForUpload: repo.entriesForUpload,
      onPhase: onPhase,
    );
    final settings = await _syncRecords<I88Setting>(
      key: 'i88_settings.json',
      fromJson: I88Setting.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeSettingsFromCloud,
      allForUpload: repo.settingsForUpload,
    );
    // 操作紀錄（2026-11-04）：只增不刪，兩邊聯集。
    final log = await _syncRecords<I88LogEntry>(
      key: 'i88_log.json',
      fromJson: I88LogEntry.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeLogFromCloud,
      allForUpload: repo.logForUpload,
    );
    return (
      downloaded: entries.downloaded + settings.downloaded + log.downloaded,
      uploaded: entries.uploaded + settings.uploaded + log.uploaded,
    );
  }

  /// 記帳（2026-11-03）：帳戶（`ledger_accounts.json`）、交易
  /// （`ledger_transactions.json`）、對帳點（`ledger_checkpoints.json`）、
  /// 預算（`ledger_budgets.json`）四個檔各自比對、各自跳過，筆數加總。
  Future<({int downloaded, int uploaded})> syncLedger(
    LedgerRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) async {
    final accounts = await _syncRecords<LedgerAccount>(
      key: 'ledger_accounts.json',
      fromJson: LedgerAccount.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeAccountsFromCloud,
      allForUpload: repo.accountsForUpload,
      onPhase: onPhase,
    );
    final txs = await _syncRecords<LedgerTx>(
      key: 'ledger_transactions.json',
      fromJson: LedgerTx.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeTransactionsFromCloud,
      allForUpload: repo.transactionsForUpload,
    );
    final cps = await _syncRecords<LedgerCheckpoint>(
      key: 'ledger_checkpoints.json',
      fromJson: LedgerCheckpoint.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeCheckpointsFromCloud,
      allForUpload: repo.checkpointsForUpload,
    );
    final budgets = await _syncRecords<LedgerBudget>(
      key: 'ledger_budgets.json',
      fromJson: LedgerBudget.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeBudgetsFromCloud,
      allForUpload: repo.budgetsForUpload,
    );
    // 操作紀錄：只增不刪，兩邊聯集。
    final log = await _syncRecords<LedgerLogEntry>(
      key: 'ledger_log.json',
      fromJson: LedgerLogEntry.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeLogFromCloud,
      allForUpload: repo.logForUpload,
    );
    // 每月訂閱（2026-11-05）：單純紀錄，跟記帳一起同步，刪除用墓碑。
    final subs = await _syncRecords<LedgerSubscription>(
      key: 'ledger_subscriptions.json',
      fromJson: LedgerSubscription.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeSubscriptionsFromCloud,
      allForUpload: repo.subscriptionsForUpload,
    );
    final all = [accounts, txs, cps, budgets, log, subs];
    return (
      downloaded: all.fold(0, (s, r) => s + r.downloaded),
      uploaded: all.fold(0, (s, r) => s + r.uploaded),
    );
  }

  /// 喝酒記錄（`drinking.json`），各自獨立一份，不跟其他紀錄共用。
  Future<({int downloaded, int uploaded})> syncDrinking(
    DrinkingRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) => _syncRecords<DrinkingEntry>(
    key: 'drinking.json',
    fromJson: DrinkingEntry.fromJson,
    toJson: (e) => e.toJson(),
    mergeFromCloud: repo.mergeFromCloud,
    allForUpload: repo.allForUpload,
    onPhase: onPhase,
  );

  /// 書櫃（`books.json`，2026-12-08）：五個分頁共用的那一份書單。
  Future<({int downloaded, int uploaded})> syncBooks(
    BookRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) => _syncRecords<Book>(
    key: 'books.json',
    fromJson: Book.fromJson,
    toJson: (e) => e.toJson(),
    mergeFromCloud: repo.mergeFromCloud,
    allForUpload: repo.allForUpload,
    onPhase: onPhase,
  );

  /// 接案雷達（2026-12-10）：關鍵字（`job_radar_keywords.json`）跟找到的
  /// 貼文（`job_radar_hits.json`，同步是為了多台裝置不重複推 Telegram）。
  /// Threads／Telegram token 不同步（帳密類只存本機）。
  Future<({int downloaded, int uploaded})> syncJobRadar(
    JobRadarRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) async {
    final kw = await _syncRecords<JobKeyword>(
      key: 'job_radar_keywords.json',
      fromJson: JobKeyword.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeKeywordsFromCloud,
      allForUpload: repo.keywordsForUpload,
      onPhase: onPhase,
    );
    final hits = await _syncRecords<JobHit>(
      key: 'job_radar_hits.json',
      fromJson: JobHit.fromJson,
      toJson: (e) => e.toJson(),
      mergeFromCloud: repo.mergeHitsFromCloud,
      allForUpload: repo.hitsForUpload,
      onPhase: onPhase,
    );
    return (
      downloaded: kw.downloaded + hits.downloaded,
      uploaded: kw.uploaded + hits.uploaded,
    );
  }

  /// 五十音／詞彙考試紀錄（`kana_exam.json`）。
  Future<({int downloaded, int uploaded})> syncKanaExam(
    KanaExamRepository repo, {
    void Function(SyncPhase phase)? onPhase,
  }) => _syncRecords<KanaExamEntry>(
    key: 'kana_exam.json',
    fromJson: KanaExamEntry.fromJson,
    toJson: (e) => e.toJson(),
    mergeFromCloud: repo.mergeFromCloud,
    allForUpload: repo.allForUpload,
    onPhase: onPhase,
  );

  Future<List<SyncLogEntry>> _fetchCloudLog() async {
    final bytes = await _client.getObject('sync_log.json');
    if (bytes == null) return const [];
    final decoded = jsonDecode(utf8.decode(bytes)) as List;
    return decoded
        .cast<Map<String, dynamic>>()
        .map(SyncLogEntry.fromJson)
        .toList();
  }

  /// 同步紀錄本身也要同步（2026-09-24 使用者要求）：下載聯集合併→
  /// 把合併後的完整紀錄上傳覆蓋。log 只增不刪，所以不會有覆蓋掉別台
  /// 資料的問題。呼叫端要在寫完「這次同步」那筆紀錄之後才呼叫，這樣
  /// 這筆也會一起上傳。回傳從雲端新併進來幾筆。
  Future<({int downloaded, int uploaded})> syncLog(
    SyncLogRepository repo,
  ) async {
    final cloud = await _fetchCloudLog();
    final downloaded = cloud.isEmpty ? 0 : await repo.mergeFromCloud(cloud);
    final all = await repo.loadAll();
    // log 只增不刪，上傳異動＝本機比雲端多出來、雲端還沒有的那幾筆
    // （2026-09-29 使用者發現：原本只回傳下載數，上傳一直看不到）。
    final cloudIds = {for (final e in cloud) e.identity};
    final uploaded = all.where((e) => !cloudIds.contains(e.identity)).length;
    final bytes = utf8.encode(jsonEncode([for (final e in all) e.toJson()]));
    await _client.putObject('sync_log.json', Uint8List.fromList(bytes));
    return (downloaded: downloaded, uploaded: uploaded);
  }

  Future<List<AppLogEntry>> _fetchCloudErrorLog() async {
    final bytes = await _client.getObject('error_log.json');
    if (bytes == null) return const [];
    final decoded = jsonDecode(utf8.decode(bytes)) as List;
    return decoded
        .cast<Map<String, dynamic>>()
        .map(AppLogEntry.fromJson)
        .toList();
  }

  /// 除錯頁的錯誤日誌也同步（2026-09-24 使用者要求），做法跟 [syncLog]
  /// 一樣：只增不刪，下載聯集合併→上傳完整內容。回傳從雲端新併進來
  /// 幾筆；呼叫端要接著用 [AppLog.restore] 把合併結果放回畫面。
  Future<({int downloaded, int uploaded})> syncErrorLog(
    ErrorLogRepository repo,
  ) async {
    final cloud = await _fetchCloudErrorLog();
    final downloaded = cloud.isEmpty ? 0 : await repo.mergeFromCloud(cloud);
    final all = await repo.loadAll();
    // 同 [syncLog]：只增不刪，上傳異動＝本機有、雲端還沒有的那幾筆。
    final cloudIds = {for (final e in cloud) e.identity};
    final uploaded = all.where((e) => !cloudIds.contains(e.identity)).length;
    final bytes = utf8.encode(jsonEncode([for (final e in all) e.toJson()]));
    await _client.putObject('error_log.json', Uint8List.fromList(bytes));
    return (downloaded: downloaded, uploaded: uploaded);
  }

  /// 「備份雲端資料」按鈕用：把 R2 bucket 裡**所有檔案**原封不動打包成
  /// 一個 zip，路徑跟雲端一樣（例如 `yt_video_cache/頻道id.json`）。純讀，
  /// 不合併也不寫回本機。2026-10-08 改成這樣（使用者問：雲端存什麼，備份
  /// 就該拿到一整包壓縮檔吧？）——原本是挑幾個功能組成一份 JSON，後來加
  /// 的交易、負債、抽菸、喝酒等功能都沒包進去；現在照雲端實際的檔案清單
  /// 打包，之後加什麼功能都不用回來改這裡。
  Future<({Uint8List zip, int fileCount, int totalBytes})>
  fetchBackupZip() async {
    final keys = await _client.listKeys();
    final archive = Archive();
    var total = 0;
    // 一次抓 6 個，檔案多（影片快取一個頻道一個檔）時不用一個一個等。
    for (var i = 0; i < keys.length; i += 6) {
      final batch = keys.skip(i).take(6).toList();
      final files = await Future.wait(batch.map(_client.getObject));
      for (var j = 0; j < batch.length; j++) {
        final bytes = files[j];
        if (bytes == null) continue;
        total += bytes.length;
        archive.addFile(ArchiveFile(batch[j], bytes.length, bytes));
      }
    }
    archive.addFile(
      ArchiveFile.string(
        '_備份說明.txt',
        'Lume 雲端資料備份\n'
            '打包時間：${DateTime.now().toIso8601String()}\n'
            '檔案數：${archive.length}\n'
            '每個 .json 都是雲端上原本的檔案，路徑跟雲端一樣。\n',
      ),
    );
    final zip = ZipEncoder().encode(archive);
    return (
      zip: Uint8List.fromList(zip),
      fileCount: archive.length - 1,
      totalBytes: total,
    );
  }
}
