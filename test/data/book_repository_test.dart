import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lume/data/repositories/book_repository.dart';
import 'package:lume/data/services/book_search_service.dart';
import 'package:lume/domain/models/book.dart';

import '../support/poke.dart';

/// 書櫃資料（2026-12-08）：存、改、刪（墓碑）、雲端合併；搜尋封面（Google Books）。
void main() {
  Book bk(String id, {String title = '書', DateTime? updated}) =>
      Book(id: id, title: title, addedAt: DateTime(2026), updatedAt: updated);

  group('BookRepository', () {
    test('空的；存一本；同 id 再存是換掉不是多一本', () async {
      final repo = BookRepository(MemoryStore());
      expect(await repo.loadAll(), isEmpty);
      final a = await repo.save(bk('1', title: 'A'));
      expect(a.updatedAt, isNotNull);
      await repo.save(bk('1', title: 'A2'));
      await repo.save(bk('2', title: 'B'));
      expect((await repo.loadAll()).map((b) => b.title), ['A2', 'B']);
    });

    test('刪除留墓碑：畫面看不到、同步看得到；刪不存在的不會壞', () async {
      final repo = BookRepository(MemoryStore());
      await repo.save(bk('1'));
      await repo.delete('1');
      await repo.delete('nope');
      expect(await repo.loadAll(), isEmpty);
      expect((await repo.allForUpload()).single.deletedAt, isNotNull);
    });

    test('雲端合併：空的不動；新的加進來；比較新的贏', () async {
      final repo = BookRepository(MemoryStore());
      expect(await repo.mergeFromCloud(const []), 0);
      await repo.save(bk('1', title: '本機'));
      final n = await repo.mergeFromCloud([
        bk('1', title: '雲端新', updated: DateTime(2100)),
        bk('2', title: '雲端加的', updated: DateTime(2026)),
      ]);
      expect(n, 2);
      expect((await repo.loadAll()).map((b) => b.title), ['雲端新', '雲端加的']);
      expect(
        await repo.mergeFromCloud([
          bk('2', title: '舊的', updated: DateTime(2000)),
        ]),
        0,
      );
    });

    test('newId 不重複', () async {
      final a = BookRepository.newId();
      await Future<void>.delayed(const Duration(milliseconds: 2));
      expect(BookRepository.newId(), isNot(a));
    });
  });

  group('BookSearchService', () {
    test('空白不打網路', () async {
      var called = false;
      final s = BookSearchService(
        client: MockClient((_) async {
          called = true;
          return http.Response('{}', 200);
        }),
      );
      expect(await s.search('  '), isEmpty);
      expect(called, isFalse);
    });

    test('解析書名＋副標、作者、頁數、封面改 https；沒書名的略過；沒封面是 null', () async {
      late Uri asked;
      final s = BookSearchService(
        client: MockClient((req) async {
          asked = req.url;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'items': [
                  {
                    'volumeInfo': {
                      'title': '原子習慣',
                      'subtitle': '細微改變帶來巨大成就',
                      'authors': ['James Clear', '蔡世偉'],
                      'pageCount': 320,
                      'imageLinks': {
                        'thumbnail': 'http://books.google.com/x?id=1&edge=curl',
                      },
                    },
                  },
                  {
                    'volumeInfo': {
                      'title': '小王子',
                      'imageLinks': {'smallThumbnail': 'http://b/s'},
                    },
                  },
                  {
                    'volumeInfo': {'title': '沒有封面'},
                  },
                  {
                    'volumeInfo': {'title': '封面怪', 'imageLinks': 'x'},
                  },
                  {
                    'volumeInfo': {
                      'title': '空連結',
                      'imageLinks': <String, dynamic>{},
                    },
                  },
                  {
                    'volumeInfo': {'title': ''},
                  },
                  {'id': '沒有 volumeInfo'},
                ],
              }),
            ),
            200,
          );
        }),
      );
      final hits = await s.search(' 原子 ');
      expect(asked.queryParameters['q'], '原子');
      expect(hits.length, 5);
      expect(hits[0].title, '原子習慣：細微改變帶來巨大成就');
      expect(hits[0].author, 'James Clear、蔡世偉');
      expect(hits[0].pages, 320);
      expect(hits[0].coverUrl, 'https://books.google.com/x?id=1');
      expect(
        (hits[1].author, hits[1].pages, hits[1].coverUrl),
        ('', null, 'https://b/s'),
      );
      expect(hits[2].coverUrl, isNull);
      expect(hits[3].coverUrl, isNull);
      expect(hits[4].coverUrl, isNull);
    });

    test('沒有結果（沒有 items）回空；伺服器錯誤丟出看得懂的訊息', () async {
      final ok = BookSearchService(
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      expect(await ok.search('x'), isEmpty);
      final bad = BookSearchService(
        client: MockClient((_) async => http.Response('', 503)),
      );
      expect(
        () => bad.search('x'),
        throwsA(
          isA<BookSearchException>().having(
            (e) => e.toString(),
            'msg',
            '搜尋失敗（503）',
          ),
        ),
      );
      // 預設建構子也能建（用真的 http.Client，不打網路）。
      expect(BookSearchService(), isA<BookSearchService>());
    });
  });
}
