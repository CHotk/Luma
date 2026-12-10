import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lume/data/repositories/job_radar_repository.dart';
import 'package:lume/data/services/job_radar_service.dart';
import 'package:lume/domain/models/job_radar.dart';

import '../support/poke.dart';

/// 接案雷達（2026-12-10）：關鍵字、找到的貼文（不重複、狀態、推過沒）、金鑰、
/// 雲端合併；Threads 搜尋／發文、Telegram 推送／抓對話 id；跑一輪的流程。
void main() {
  JobHit hit(String id, {String kw = '外包', DateTime? found, String? link}) =>
      JobHit(
        id: id,
        keyword: kw,
        text: '徵 $id',
        username: 'u$id',
        permalink: link ?? 'https://www.threads.net/p/$id',
        foundAt: found ?? DateTime(2026, 12, 10),
      );

  group('model', () {
    test('JobKeyword／JobHit JSON 來回；壞的狀態當新的', () {
      final k = JobKeyword(
        id: '1',
        word: 'Flutter',
        addedAt: DateTime(2026),
        deletedAt: DateTime(2026, 2),
      );
      final k2 = JobKeyword.fromJson(k.toJson());
      expect(k2.word, 'Flutter');
      expect(k2.deletedAt, DateTime(2026, 2));
      expect(k2.syncedAt, DateTime(2026));
      expect(
        JobKeyword.fromJson({'id': 'x', 'addedAt': '2026-01-01'}).word,
        '',
      );

      final h = hit('9').copyWith(status: JobHitStatus.replied, notified: true);
      final h2 = JobHit.fromJson(h.toJson());
      expect(h2.status, JobHitStatus.replied);
      expect(h2.notified, isTrue);
      expect(h2.postedAt, isNull);
      final bad = JobHit.fromJson({
        'id': 'b',
        'foundAt': '2026-12-10T00:00:00',
        'status': '亂寫',
        'postedAt': '不是日期',
      });
      expect(bad.status, JobHitStatus.fresh);
      expect(bad.postedAt, isNull);
      expect(bad.text, '');
      expect(bad.notified, isFalse);
    });

    test('Telegram 內文：短的整段、長的截 300 字、emoji 不切半', () {
      expect(jobRadarTelegramShort, contains('「外包」'));
      final long = JobHit(
        id: 'l',
        keyword: 'k',
        text: '😀' * 400,
        username: 'u',
        permalink: '',
        foundAt: DateTime(2026),
      );
      final t = jobHitTelegramText(long);
      expect(t.endsWith('…'), isTrue);
      expect('😀'.allMatches(t).length, 300);
    });
  });

  group('JobRadarRepository', () {
    test('關鍵字：加、空白不加、重複（不分大小寫）不加、刪留墓碑', () async {
      final repo = JobRadarRepository(MemoryStore());
      expect(await repo.loadKeywords(), isEmpty);
      expect(await repo.addKeyword(' Flutter '), isTrue);
      expect(await repo.addKeyword('flutter'), isFalse);
      expect(await repo.addKeyword('   '), isFalse);
      expect(await repo.addKeyword('外包'), isTrue);
      final ks = await repo.loadKeywords();
      expect(ks.map((k) => k.word), ['Flutter', '外包']);
      await repo.deleteKeyword(ks.first.id);
      await repo.deleteKeyword('nope');
      expect((await repo.loadKeywords()).map((k) => k.word), ['外包']);
      expect(await repo.keywordsForUpload(), hasLength(2));
      // 刪掉之後可以再加回來。
      expect(await repo.addKeyword('Flutter'), isTrue);
    });

    test('貼文：只回沒看過的、同批重複算一次、新的在前', () async {
      final repo = JobRadarRepository(MemoryStore());
      expect(await repo.loadHits(), isEmpty);
      final a = await repo.addFound([
        hit('1', found: DateTime(2026, 1)),
        hit('2', found: DateTime(2026, 2)),
        hit('2', kw: '別的'),
      ]);
      expect(a.map((h) => h.id), ['1', '2']);
      expect(await repo.addFound([hit('1')]), isEmpty);
      expect((await repo.loadHits()).map((h) => h.id), ['2', '1']);
      expect(await repo.hitsForUpload(), hasLength(2));
    });

    test('改狀態、標成推過；空的、不存在的不動', () async {
      final store = MemoryStore();
      final repo = JobRadarRepository(store);
      await repo.addFound([hit('1'), hit('2')]);
      await repo.setStatus('1', JobHitStatus.skipped);
      await repo.markNotified(['2']);
      await repo.markNotified(const []);
      final before = store.data['job_radar.hits.v1'];
      await repo.setStatus('nope', JobHitStatus.replied);
      expect(store.data['job_radar.hits.v1'], before);
      final hs = {for (final h in await repo.loadHits()) h.id: h};
      expect(hs['1']!.status, JobHitStatus.skipped);
      expect(hs['1']!.updatedAt, isNotNull);
      expect(hs['2']!.notified, isTrue);
    });

    test('雲端合併：空的不動；比較新的贏；刪除的關鍵字跟著刪', () async {
      final repo = JobRadarRepository(MemoryStore());
      expect(await repo.mergeKeywordsFromCloud(const []), 0);
      expect(await repo.mergeHitsFromCloud(const []), 0);
      await repo.addKeyword('A');
      final a = (await repo.loadKeywords()).single;
      final n = await repo.mergeKeywordsFromCloud([
        a.copyWith(updatedAt: DateTime(2100), deletedAt: DateTime(2100)),
        JobKeyword(id: 'c', word: '雲端', addedAt: DateTime(2026)),
      ]);
      expect(n, 2);
      expect((await repo.loadKeywords()).map((k) => k.word), ['雲端']);

      await repo.addFound([hit('1')]);
      final m = await repo.mergeHitsFromCloud([
        hit('1').copyWith(notified: true, updatedAt: DateTime(2100)),
        hit('2'),
      ]);
      expect(m, 2);
      final hs = await repo.loadHits();
      expect(hs.firstWhere((h) => h.id == '1').notified, isTrue);
      expect(hs, hasLength(2));
    });

    test('金鑰：存、去空白、清空就刪；上次搜尋時間', () async {
      final store = MemoryStore();
      final repo = JobRadarRepository(store);
      expect(await repo.threadsToken(), '');
      expect(await repo.lastCheck(), isNull);
      await repo.saveCredentials(
        threadsToken: ' t ',
        telegramToken: 'b',
        telegramChatId: '42',
      );
      expect(await repo.threadsToken(), 't');
      expect(await repo.telegramToken(), 'b');
      expect(await repo.telegramChatId(), '42');
      await repo.saveCredentials(
        threadsToken: '',
        telegramToken: 'b',
        telegramChatId: ' ',
      );
      expect(store.data.containsKey('job_radar.threads_token'), isFalse);
      expect(await repo.telegramChatId(), '');
      await repo.saveLastCheck(DateTime(2026, 12, 10, 9));
      expect(await repo.lastCheck(), DateTime(2026, 12, 10, 9));
      store.data['job_radar.last_check'] = '壞的';
      expect(await repo.lastCheck(), isNull);
    });

    test('newId 不重複', () async {
      final a = JobRadarRepository.newId();
      await Future<void>.delayed(const Duration(milliseconds: 2));
      expect(JobRadarRepository.newId(), isNot(a));
    });
  });

  group('JobRadarService', () {
    http.Response json(Object body, [int code = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      code,
      headers: {'content-type': 'application/json'},
    );

    test('搜 Threads：參數、解析、沒 id 的丟掉、沒資料回空', () async {
      late Uri asked;
      final api = JobRadarService(
        client: MockClient((req) async {
          asked = req.url;
          if (req.url.queryParameters['q'] == '空') return json({});
          return json({
            'data': [
              {
                'id': '1',
                'text': '徵 Flutter',
                'username': 'boss',
                'permalink': 'https://t/1',
                'timestamp': '2026-12-10T01:00:00+0000',
              },
              {'id': 2},
              {'text': '沒有 id'},
            ],
          });
        }),
      );
      final at = DateTime(2026, 12, 10);
      final hs = await api.searchThreads('TK', 'Flutter', now: at);
      expect(asked.host, 'graph.threads.net');
      expect(asked.path, '/v1.0/keyword_search');
      expect(asked.queryParameters['search_type'], 'RECENT');
      expect(asked.queryParameters['access_token'], 'TK');
      expect(hs.map((h) => h.id), ['1', '2']);
      expect(hs.first.username, 'boss');
      expect(hs.first.postedAt, DateTime.utc(2026, 12, 10, 1));
      expect(hs.last.postedAt, isNull);
      expect(hs.first.foundAt, at);
      expect(hs.last.text, '');
      expect(await api.searchThreads('TK', '空'), isEmpty);
    });

    test('錯誤：Threads 的 error.message、Telegram 的 description、不是 JSON', () async {
      final api = JobRadarService(
        client: MockClient((req) async {
          if (req.url.host == 'graph.threads.net') {
            return json({
              'error': {'message': 'Invalid token'},
            }, 400);
          }
          if (req.url.path.endsWith('getUpdates')) {
            return http.Response('<html>', 502);
          }
          return json({'ok': false, 'description': 'chat not found'}, 400);
        }),
      );
      await expectLater(
        api.searchThreads('x', 'k'),
        throwsA(
          isA<JobRadarException>().having(
            (e) => e.toString(),
            'msg',
            'Threads 搜尋失敗（400）Invalid token',
          ),
        ),
      );
      await expectLater(
        api.sendTelegram('b', 'c', 'hi'),
        throwsA(
          isA<JobRadarException>().having(
            (e) => e.message,
            'msg',
            contains('chat not found'),
          ),
        ),
      );
      await expectLater(
        api.findTelegramChatId('b'),
        throwsA(
          isA<JobRadarException>().having(
            (e) => e.message,
            'msg',
            'Telegram 讀取失敗（502）',
          ),
        ),
      );
    });

    test('發 Threads：先建容器再發佈', () async {
      final calls = <Uri>[];
      final api = JobRadarService(
        client: MockClient((req) async {
          calls.add(req.url);
          return req.url.path.endsWith('/me/threads')
              ? json({'id': 'C1'})
              : json({'id': 'P1'});
        }),
      );
      expect(await api.publishThreads('TK', '接案中'), 'P1');
      expect(calls.first.path, '/v1.0/me/threads');
      expect(calls.first.queryParameters['text'], '接案中');
      expect(calls.first.queryParameters['media_type'], 'TEXT');
      expect(calls.last.path, '/v1.0/me/threads_publish');
      expect(calls.last.queryParameters['creation_id'], 'C1');
    });

    test('Telegram：有連結帶按鈕、沒連結不帶；抓對話 id', () async {
      final bodies = <Map<String, dynamic>>[];
      var updates = <Object>[];
      final api = JobRadarService(
        client: MockClient((req) async {
          if (req.url.path.endsWith('getUpdates')) {
            return json({'ok': true, 'result': updates});
          }
          expect(req.url.path, '/botBT/sendMessage');
          bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          return json({'ok': true});
        }),
      );
      await api.sendTelegram('BT', '42', 'hi', link: 'https://t/1');
      await api.sendTelegram('BT', '42', 'hi', link: '');
      expect(bodies.first['chat_id'], '42');
      expect(
        bodies.first['reply_markup']['inline_keyboard'][0][0]['url'],
        'https://t/1',
      );
      expect(bodies.last.containsKey('reply_markup'), isFalse);

      expect(await api.findTelegramChatId('BT'), isNull);
      updates = [
        {
          'message': {
            'chat': {'id': 1},
          },
        },
        {
          'my_chat_member': {
            'chat': {'id': 2},
          },
        },
        {'edited_message': {}},
      ];
      expect(await api.findTelegramChatId('BT'), '2');
    });
  });

  group('runJobRadarCheck', () {
    Future<JobRadarRepository> ready({bool telegram = true}) async {
      final repo = JobRadarRepository(MemoryStore());
      await repo.saveCredentials(
        threadsToken: 'TK',
        telegramToken: telegram ? 'BT' : '',
        telegramChatId: telegram ? '42' : '',
      );
      await repo.addKeyword('外包');
      await repo.addKeyword('壞');
      return repo;
    }

    test('沒 token、沒關鍵字：不打網路直接回', () async {
      final api = _FakeApi();
      final repo = JobRadarRepository(MemoryStore());
      expect((await runJobRadarCheck(repo, api)).errors, ['還沒填 Threads token']);
      await repo.saveCredentials(
        threadsToken: 'TK',
        telegramToken: '',
        telegramChatId: '',
      );
      expect((await runJobRadarCheck(repo, api)).errors, ['還沒有關鍵字']);
      expect(api.searched, isEmpty);
    });

    test('一個關鍵字壞掉其他照搜；新的推 Telegram、再跑不重推', () async {
      final repo = await ready();
      final api = _FakeApi(
        hits: {
          '外包': ['1', '2'],
        },
      );
      final r = await runJobRadarCheck(repo, api, now: DateTime(2026, 12, 10));
      expect(r.fresh, 2);
      expect(r.notified, 2);
      expect(r.errors.single, startsWith('「壞」'));
      expect(api.sent.map((s) => s.$2), [
        'https://www.threads.net/p/1',
        'https://www.threads.net/p/2',
      ]);
      expect(await repo.lastCheck(), DateTime(2026, 12, 10));

      final again = await runJobRadarCheck(repo, api);
      expect(again.fresh, 0);
      expect(again.notified, 0);
      expect(api.sent, hasLength(2));
    });

    test('沒設 Telegram：只存不推；略過的不補推', () async {
      final repo = await ready(telegram: false);
      final api = _FakeApi(
        hits: {
          '外包': ['1', '2'],
        },
      );
      final r = await runJobRadarCheck(repo, api);
      expect((r.fresh, r.notified), (2, 0));
      expect(api.sent, isEmpty);

      await repo.setStatus('1', JobHitStatus.skipped);
      await repo.saveCredentials(
        threadsToken: 'TK',
        telegramToken: 'BT',
        telegramChatId: '42',
      );
      final r2 = await runJobRadarCheck(repo, api);
      expect(r2.notified, 1); // 以前沒推的補推，略過的不推
      expect(api.sent.single.$2, 'https://www.threads.net/p/2');
    });

    test('超過上限：推前 10 篇＋一則「還有 N 篇」', () async {
      final repo = await ready();
      final ids = [for (var i = 0; i < jobRadarNotifyCap + 3; i++) 'p$i'];
      final api = _FakeApi(hits: {'外包': ids});
      final r = await runJobRadarCheck(repo, api);
      expect(r.notified, ids.length);
      expect(api.sent, hasLength(jobRadarNotifyCap + 1));
      expect(api.sent.last.$1, contains('還有 3 篇'));
      expect(api.sent.last.$2, isNull);
    });

    test('Telegram 推一半失敗：推成功的標起來，剩下的下次補', () async {
      final repo = await ready();
      final api = _FakeApi(
        hits: {
          '外包': ['1', '2'],
        },
        failAfter: 1,
      );
      final r = await runJobRadarCheck(repo, api);
      expect(r.notified, 1);
      expect(r.errors.last, contains('Telegram'));
      api.failAfter = null;
      final r2 = await runJobRadarCheck(repo, api);
      expect(r2.notified, 1);
    });
  });
}

/// 短貼文推出去的內文（給 model 測試用）。
final jobRadarTelegramShort = jobHitTelegramText(
  JobHit(
    id: '1',
    keyword: '外包',
    text: '徵',
    username: 'u',
    permalink: '',
    foundAt: DateTime(2026),
  ),
);

class _FakeApi extends JobRadarService {
  _FakeApi({this.hits = const {}, this.failAfter});

  final Map<String, List<String>> hits;
  int? failAfter;
  final searched = <String>[];
  final sent = <(String, String?)>[];

  @override
  Future<List<JobHit>> searchThreads(
    String token,
    String keyword, {
    DateTime? now,
  }) async {
    searched.add(keyword);
    if (keyword == '壞') throw JobRadarException('Threads 搜尋失敗（500）');
    return [
      for (final id in hits[keyword] ?? const <String>[])
        JobHit(
          id: id,
          keyword: keyword,
          text: '徵 $id',
          username: 'u',
          permalink: 'https://www.threads.net/p/$id',
          foundAt: now ?? DateTime.now(),
        ),
    ];
  }

  @override
  Future<void> sendTelegram(
    String botToken,
    String chatId,
    String text, {
    String? link,
  }) async {
    final f = failAfter;
    if (f != null && sent.length >= f) {
      throw JobRadarException('Telegram 傳送失敗（429）');
    }
    sent.add((text, link));
  }
}
