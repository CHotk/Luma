import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/job_radar.dart';
import '../repositories/job_radar_repository.dart';

/// 呼叫 Threads／Telegram 失敗：訊息直接給使用者看。
class JobRadarException implements Exception {
  JobRadarException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 接案雷達的對外呼叫（2026-12-10）。Threads Graph API 跟 Telegram Bot API
/// 都允許網頁直接跨站呼叫（實測回 `Access-Control-Allow-Origin: *`），所以
/// 不用架後台，Lume 頁面開著就能搜、能推。
///
/// 注意：Threads 的關鍵字搜尋在 App 沒通過 `threads_keyword_search` 審核前，
/// 只搜得到自己的貼文（官方文件寫的），頁面上有寫給使用者看。
class JobRadarService {
  JobRadarService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _threads = 'graph.threads.net';

  Map<String, dynamic> _decode(http.Response res, String what) {
    Map<String, dynamic>? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } on FormatException {
      body = null;
    }
    if (res.statusCode == 200 && body != null) return body;
    final err = body?['error'];
    final msg = err is Map
        ? err['message']
        : body?['description']; // Telegram 的錯誤放在 description
    throw JobRadarException('$what失敗（${res.statusCode}）${msg ?? ''}');
  }

  /// 用一個關鍵字搜 Threads 最新的公開貼文。
  Future<List<JobHit>> searchThreads(
    String token,
    String keyword, {
    DateTime? now,
  }) async {
    final uri = Uri.https(_threads, '/v1.0/keyword_search', {
      'q': keyword,
      'search_type': 'RECENT',
      'fields': 'id,text,username,permalink,timestamp',
      'access_token': token,
    });
    final body = _decode(await _client.get(uri), 'Threads 搜尋');
    final data = (body['data'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final at = now ?? DateTime.now();
    return [
      for (final d in data)
        if (d['id'] != null)
          JobHit(
            id: d['id'].toString(),
            keyword: keyword,
            text: d['text'] as String? ?? '',
            username: d['username'] as String? ?? '',
            permalink: d['permalink'] as String? ?? '',
            postedAt: d['timestamp'] == null
                ? null
                : DateTime.tryParse(d['timestamp'] as String),
            foundAt: at,
          ),
    ];
  }

  /// 發一篇純文字 Threads：先建容器、再發佈（官方兩步驟）。回傳貼文 id。
  Future<String> publishThreads(String token, String text) async {
    final created = _decode(
      await _client.post(
        Uri.https(_threads, '/v1.0/me/threads', {
          'media_type': 'TEXT',
          'text': text,
          'access_token': token,
        }),
      ),
      'Threads 發文',
    );
    final published = _decode(
      await _client.post(
        Uri.https(_threads, '/v1.0/me/threads_publish', {
          'creation_id': '${created['id']}',
          'access_token': token,
        }),
      ),
      'Threads 發文',
    );
    return '${published['id']}';
  }

  /// 推一則 Telegram 訊息，[link] 有的話底下帶一顆「開啟貼文」按鈕。
  Future<void> sendTelegram(
    String botToken,
    String chatId,
    String text, {
    String? link,
  }) async {
    final res = await _client.post(
      Uri.https('api.telegram.org', '/bot$botToken/sendMessage'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'chat_id': chatId,
        'text': text,
        'disable_web_page_preview': true,
        if (link != null && link.isNotEmpty)
          'reply_markup': {
            'inline_keyboard': [
              [
                {'text': '開啟貼文', 'url': link},
              ],
            ],
          },
      }),
    );
    _decode(res, 'Telegram 傳送');
  }

  /// 找使用者跟機器人的對話 id：使用者先對機器人傳任何一句話，這裡讀最新
  /// 那則的 chat id。沒有訊息回 null。
  Future<String?> findTelegramChatId(String botToken) async {
    final body = _decode(
      await _client.get(
        Uri.https('api.telegram.org', '/bot$botToken/getUpdates'),
      ),
      'Telegram 讀取',
    );
    final updates = (body['result'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    for (final u in updates.reversed) {
      final msg = (u['message'] ?? u['my_chat_member']) as Map?;
      final chat = msg?['chat'] as Map?;
      if (chat?['id'] != null) return '${chat!['id']}';
    }
    return null;
  }
}

/// 一輪搜尋的結果。
typedef JobRadarRun = ({int fresh, int notified, List<String> errors});

/// 一次推最多幾篇，超過的併成一則「還有 N 篇」。
const jobRadarNotifyCap = 10;

/// 跑一輪：每個關鍵字搜一次 → 存下沒看過的 → 推到 Telegram（有設定才推）。
/// 一個關鍵字失敗不影響其他的，錯誤收在 errors。
Future<JobRadarRun> runJobRadarCheck(
  JobRadarRepository repo,
  JobRadarService api, {
  DateTime? now,
}) async {
  final at = now ?? DateTime.now();
  final errors = <String>[];
  final token = await repo.threadsToken();
  if (token.isEmpty) {
    return (fresh: 0, notified: 0, errors: ['還沒填 Threads token']);
  }
  final keywords = await repo.loadKeywords();
  if (keywords.isEmpty) {
    return (fresh: 0, notified: 0, errors: ['還沒有關鍵字']);
  }
  final found = <JobHit>[];
  for (final k in keywords) {
    try {
      found.addAll(await api.searchThreads(token, k.word, now: at));
    } on Exception catch (e) {
      errors.add('「${k.word}」$e');
    }
  }
  final fresh = await repo.addFound(found);
  await repo.saveLastCheck(at);

  final bot = await repo.telegramToken();
  final chat = await repo.telegramChatId();
  if (bot.isEmpty || chat.isEmpty) {
    return (fresh: fresh.length, notified: 0, errors: errors);
  }
  // 包含以前推失敗的（沒推過的都補推），最舊的先推。
  final pending =
      (await repo.loadHits())
          .where((h) => !h.notified && h.status == JobHitStatus.fresh)
          .toList()
        ..sort((a, b) => a.foundAt.compareTo(b.foundAt));
  final done = <String>[];
  try {
    for (final h in pending.take(jobRadarNotifyCap)) {
      await api.sendTelegram(
        bot,
        chat,
        jobHitTelegramText(h),
        link: h.permalink,
      );
      done.add(h.id);
    }
    if (pending.length > jobRadarNotifyCap) {
      final rest = pending.skip(jobRadarNotifyCap).toList();
      await api.sendTelegram(
        bot,
        chat,
        '🔎 接案雷達：還有 ${rest.length} 篇，到 Lume 的接案雷達看',
      );
      done.addAll(rest.map((h) => h.id));
    }
  } on Exception catch (e) {
    errors.add('$e');
  }
  await repo.markNotified(done);
  return (fresh: fresh.length, notified: done.length, errors: errors);
}
