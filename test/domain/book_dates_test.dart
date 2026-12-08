import 'package:flutter_test/flutter_test.dart';
import 'package:lume/domain/book_dates.dart';
import 'package:lume/domain/models/book.dart';

/// 書櫃日期規則（2026-12-08）：起訖都能是確切日期、大概年份（'2019'）、不記得（'?'）；
/// 兩頭確切才算天數，不完整的照算本數但不進平均。
void main() {
  final today = DateTime(2026, 12, 8);
  Book bk(
    String id, {
    BookStatus s = BookStatus.done,
    String? st,
    String? en,
    int r = 0,
    int? p,
    DateTime? added,
  }) => Book(
    id: id,
    title: 'T$id',
    status: s,
    start: st,
    end: en,
    rating: r,
    pages: p,
    addedAt: added ?? DateTime(2026),
  );

  group('寫法判斷', () {
    test('三種寫法跟 null', () {
      expect(bookDateMode('2026-03-14'), BookDateMode.date);
      expect(bookDateMode('2019'), BookDateMode.year);
      expect(bookDateMode('?'), BookDateMode.unknown);
      expect(bookDateMode(null), BookDateMode.date);
      expect(isFullDate('2026-03-14'), isTrue);
      expect(isFullDate('2019'), isFalse);
      expect(isFullDate(null), isFalse);
      expect(bookYearOf('2026-03-14'), 2026);
      expect(bookYearOf('2019'), 2019);
      expect(bookYearOf('?'), isNull);
      expect(bookYearOf(null), isNull);
    });

    test('日期字串、天數（同一天＝1 天、跨年、閏年）', () {
      expect(bookDateOf(DateTime(2026, 3, 4)), '2026-03-04');
      expect(daysBetween('2026-03-14', '2026-03-14'), 1);
      expect(daysBetween('2025-12-31', '2026-01-01'), 2);
      expect(daysBetween('2024-02-28', '2024-03-01'), 3);
    });

    test('顯示文字', () {
      expect(bookDateLabel('?', thisYear: 2026), '?');
      expect(bookDateLabel(null, thisYear: 2026), '?');
      expect(bookDateLabel('2019', thisYear: 2026), '約 2019 年');
      expect(bookDateLabel('2026-03-14', thisYear: 2026), '3/14');
      expect(bookDateLabel('2025-03-14', thisYear: 2026), '2025/3/14');
      expect(bookDateShort('2026-03-14'), '3/14');
      expect(bookDateShort('2019'), '2019');
      expect(bookDateShort('?'), '?');
      expect(bookDateShort(null), '?');
    });

    test('排序鍵：不記得最後、只有年份排在那年最前', () {
      expect(bookDateSortKey(null), '0000');
      expect(bookDateSortKey('?'), '0000');
      expect(bookDateSortKey('2019'), '2019-00-00');
      expect(bookDateSortKey('2019-05-01'), '2019-05-01');
    });
  });

  group('天數與說明', () {
    test('已讀：兩頭確切才算', () {
      expect(bookDays(bk('a', st: '2026-03-01', en: '2026-03-14'), today), 14);
      expect(bookDays(bk('a', st: '?', en: '2026-03-14'), today), isNull);
      expect(bookDays(bk('a', st: '2026-03-01', en: '2026'), today), isNull);
      expect(hasFullRange(bk('a', st: '2026-03-01', en: '2026-03-14')), isTrue);
      expect(hasFullRange(bk('a', st: '2026-03-01', en: '?')), isFalse);
    });

    test('閱讀中：算到今天；開始日不記得就沒有', () {
      final r = bk('r', s: BookStatus.reading, st: '2026-12-01');
      expect(bookDays(r, today), 8);
      expect(hasFullRange(r), isTrue);
      expect(bookSpanLabel(r, today), '12/1 開始・第 8 天');
      final r2 = bk('r', s: BookStatus.reading, st: '2019');
      expect(bookDays(r2, today), isNull);
      expect(bookSpanLabel(r2, today), '開始：約 2019 年・閱讀中');
    });

    test('想讀沒有天數', () {
      final w = bk('w', s: BookStatus.want, st: '2026-01-01');
      expect(bookDays(w, today), isNull);
      expect(hasFullRange(w), isFalse);
      expect(bookSpanLabel(w, today), '想讀');
    });

    test('已讀說明：完整有天數，不完整沒有', () {
      expect(
        bookSpanLabel(bk('a', st: '2026-03-01', en: '2026-03-14'), today),
        '3/1–3/14・14 天',
      );
      expect(bookSpanLabel(bk('a', st: '?', en: '2019'), today), '?–約 2019 年');
    });
  });

  group('清單', () {
    final all = [
      bk('d1', st: '2026-01-01', en: '2026-01-10', p: 100),
      bk('d2', st: '2026-02-01', en: '2026-03-01', r: 5, p: 300),
      bk('d3', st: '?', en: '2026', r: 3),
      bk('d4', st: '2025-05-01', en: '2025-05-02'),
      bk('d5', st: '?', en: '?'),
      bk('d6', st: '2019', en: '2019'),
      bk('r1', s: BookStatus.reading, st: '2026-11-01'),
      bk('r2', s: BookStatus.reading, st: '2026-12-01'),
      bk('w1', s: BookStatus.want, added: DateTime(2026, 5)),
      bk('w2', s: BookStatus.want, added: DateTime(2026, 1)),
    ];

    test('已讀照讀完排、閱讀中照開始排、想讀照加入排', () {
      expect(doneBooks(all).map((b) => b.id), [
        'd2',
        'd1',
        'd3',
        'd4',
        'd6',
        'd5',
      ]);
      expect(readingBooks(all).map((b) => b.id), ['r2', 'r1']);
      expect(wantBooks(all).map((b) => b.id), ['w2', 'w1']);
    });

    test('每年、年份不記得、有哪些年', () {
      expect(doneInYear(all, 2026).map((b) => b.id), ['d2', 'd1', 'd3']);
      expect(doneUnknownYear(all).map((b) => b.id), ['d5']);
      expect(doneYears(all), [2026, 2025, 2019]);
    });

    test('年度回顧：不完整的照算本數、不進平均跟最快最久', () {
      final s = BookYearStats(all, 2026, today);
      expect(s.done.length, 3);
      expect(s.timed.map((b) => b.id), ['d2', 'd1']);
      expect(s.avgDays, 20); // (10 + 29) / 2 = 19.5 → 20
      expect(s.fastest!.id, 'd1');
      expect(s.slowest!.id, 'd2');
      expect(s.favorite!.id, 'd2');
      expect(s.pages, 400);
      expect(s.byMonth[0].map((b) => b.id), ['d1']);
      expect(s.byMonth[2].map((b) => b.id), ['d2']);
      expect(s.noMonth.map((b) => b.id), ['d3']);
    });

    test('年度回顧：沒書／只有一本有天數（沒有最久）／都沒評分', () {
      final empty = BookYearStats(all, 2030, today);
      expect(empty.done, isEmpty);
      expect(empty.avgDays, isNull);
      expect(empty.fastest, isNull);
      expect(empty.favorite, isNull);
      final one = BookYearStats(all, 2025, today);
      expect(one.fastest!.id, 'd4');
      expect(one.slowest, isNull);
      expect(one.favorite, isNull);
    });

    test('某天在讀：未來的日子沒有；閱讀中算到今天', () {
      expect(readingOn(all, '2026-12-09', today), isEmpty);
      expect(readingOn(all, '2026-01-05', today).map((b) => b.id), ['d1']);
      expect(readingOn(all, '2026-12-05', today).map((b) => b.id), [
        'r1',
        'r2',
      ]);
      expect(readingOn(all, '2026-12-08', today).map((b) => b.id), [
        'r1',
        'r2',
      ]);
    });

    test('閱讀日誌：只收確切日期，同一天讀完排在開始前', () {
      final ev = bookEventsInYear([
        ...all,
        bk('x', st: '2026-03-01', en: '2026-04-01'),
      ], 2026);
      expect(ev.map((e) => '${e.date}${e.isStart ? 's' : 'e'}${e.book.id}'), [
        '2026-12-01sr2',
        '2026-11-01sr1',
        '2026-04-01ex',
        '2026-03-01ed2',
        '2026-03-01sx',
        '2026-02-01sd2',
        '2026-01-10ed1',
        '2026-01-01sd1',
      ]);
      // 同一天兩筆都是開始。
      final same = bookEventsInYear([
        bk('p', s: BookStatus.reading, st: '2026-05-01'),
        bk('q', s: BookStatus.reading, st: '2026-05-01'),
      ], 2026);
      expect(same.length, 2);
    });
  });

  group('改狀態、改日期、切寫法', () {
    final base = bk('b', s: BookStatus.want);

    test('想讀 → 閱讀中記今天；→ 已讀記今天讀完；→ 想讀清掉日期', () {
      final r = applyBookStatus(base, BookStatus.reading, today);
      expect(
        (r.status, r.start, r.end),
        (BookStatus.reading, '2026-12-08', null),
      );
      final d = applyBookStatus(r.copyWith(start: '?'), BookStatus.done, today);
      expect((d.start, d.end), ('?', '2026-12-08'));
      final w = applyBookStatus(d, BookStatus.want, today);
      expect((w.start, w.end), (null, null));
      final d2 = applyBookStatus(base, BookStatus.done, today);
      expect((d2.start, d2.end), ('2026-12-08', '2026-12-08'));
    });

    test('讀完比開始早：改開始把讀完拉過來、改讀完把開始拉過來', () {
      final b = bk('b', st: '2026-03-01', en: '2026-03-10');
      final s = setBookDate(b, isStart: true, value: '2026-03-20');
      expect((s.start, s.end), ('2026-03-20', '2026-03-20'));
      final e = setBookDate(b, isStart: false, value: '2026-02-01');
      expect((e.start, e.end), ('2026-02-01', '2026-02-01'));
      final ok = setBookDate(b, isStart: false, value: '?');
      expect((ok.start, ok.end), ('2026-03-01', '?'));
    });

    test('切寫法保留知道的部分', () {
      expect(
        switchBookDateMode('2019-05-01', BookDateMode.unknown, today),
        '?',
      );
      expect(
        switchBookDateMode('2019-05-01', BookDateMode.year, today),
        '2019',
      );
      expect(switchBookDateMode('?', BookDateMode.year, today), '2026');
      expect(
        switchBookDateMode('2019-05-01', BookDateMode.date, today),
        '2019-05-01',
      );
      expect(
        switchBookDateMode('2019', BookDateMode.date, today),
        '2019-01-01',
      );
      expect(
        switchBookDateMode('2026', BookDateMode.date, today),
        '2026-12-08',
      );
      expect(switchBookDateMode('?', BookDateMode.date, today), '2026-12-08');
    });
  });

  group('Book', () {
    test('JSON 來回、缺欄位用預設、壞狀態退回想讀', () {
      final b = Book(
        id: '1',
        title: '書',
        author: '人',
        status: BookStatus.done,
        start: '?',
        end: '2019',
        rating: 4,
        progress: 30,
        pages: 200,
        note: '好',
        coverUrl: 'https://x',
        coverBase64: 'AAAA',
        addedAt: DateTime(2026, 1, 2),
        updatedAt: DateTime(2026, 1, 3),
        deletedAt: DateTime(2026, 1, 4),
      );
      expect(Book.fromJson(b.toJson()).toJson(), b.toJson());
      final m = Book.fromJson({
        'id': '2',
        'status': 'nope',
        'addedAt': '2026-01-01T00:00:00.000',
      });
      expect(
        (m.title, m.author, m.status, m.rating, m.progress),
        ('', '', BookStatus.want, 0, 0),
      );
      expect(m.syncedAt, DateTime(2026));
      expect(b.syncedAt, DateTime(2026, 1, 3));
    });

    test('copyWith 可以清成 null，沒給的保留', () {
      final b = bk(
        'c',
        st: '2026-01-01',
        en: '2026-01-02',
      ).copyWith(note: 'n', coverUrl: 'u', coverBase64: 'b', pages: 3);
      final c = b.copyWith(
        start: null,
        note: null,
        coverUrl: null,
        coverBase64: null,
        pages: null,
      );
      expect(
        (c.start, c.end, c.note, c.coverUrl, c.coverBase64, c.pages),
        (null, '2026-01-02', null, null, null, null),
      );
      expect(b.copyWith().toJson(), b.toJson());
    });
  });
}
