import 'models/book.dart';

/// 書櫃日期的判斷、顯示、統計，全部集中在這裡（日期三種寫法見 [Book]）。
///
/// 規則（2026-12-08 使用者要求起訖都能填未知）：
/// - 開始跟讀完兩頭都是確切日期才算「讀了幾天」；不完整的不算天數。
/// - 不完整的書照算「讀完幾本」（有年份就算那一年），但不進平均天數、
///   最快／最久讀完，也畫不進時間軸、月曆。
/// - 年份不記得的書不屬於任何一年，另外列。

/// 日期欄現在是哪一種寫法。
enum BookDateMode { date, year, unknown }

/// 不記得。
const bookDateUnknown = '?';

BookDateMode bookDateMode(String? s) {
  if (s == bookDateUnknown) return BookDateMode.unknown;
  if (s != null && s.length == 4) return BookDateMode.year;
  return BookDateMode.date;
}

/// 是不是確切日期（yyyy-MM-dd）。
bool isFullDate(String? s) => s != null && s.length == 10;

/// 確切日期或年份都有年；不記得／沒有就是 null。
int? bookYearOf(String? s) =>
    s == null || s == bookDateUnknown ? null : int.tryParse(s.substring(0, 4));

DateTime parseBookDate(String s) => DateTime.parse(s);

/// DateTime → 'yyyy-MM-dd'。
String bookDateOf(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// 兩個確切日期之間共幾天（同一天算 1 天）。
int daysBetween(String a, String b) =>
    DateTime.utc(
          int.parse(b.substring(0, 4)),
          int.parse(b.substring(5, 7)),
          int.parse(b.substring(8, 10)),
        )
        .difference(
          DateTime.utc(
            int.parse(a.substring(0, 4)),
            int.parse(a.substring(5, 7)),
            int.parse(a.substring(8, 10)),
          ),
        )
        .inDays +
    1;

/// 顯示用：`?`、`約 2019 年`、今年的寫 `3/14`、別年的寫 `2025/3/14`。
String bookDateLabel(String? s, {required int thisYear}) {
  switch (bookDateMode(s)) {
    case BookDateMode.unknown:
      return '?';
    case BookDateMode.year:
      return '約 $s 年';
    case BookDateMode.date:
      if (!isFullDate(s)) return '?';
      final d = parseBookDate(s!);
      return d.year == thisYear
          ? '${d.month}/${d.day}'
          : '${d.year}/${d.month}/${d.day}';
  }
}

/// 短的：`3/14`、`2019`、`?`（書櫃緞帶、書脊用）。
String bookDateShort(String? s) {
  if (isFullDate(s)) {
    final d = parseBookDate(s!);
    return '${d.month}/${d.day}';
  }
  return bookDateMode(s) == BookDateMode.year ? s! : '?';
}

/// 讀了幾天：已讀的是開始到讀完，閱讀中的是開始到今天。兩頭不是確切日期就 null。
int? bookDays(Book b, DateTime today) {
  if (!isFullDate(b.start)) return null;
  if (b.status == BookStatus.done) {
    return isFullDate(b.end) ? daysBetween(b.start!, b.end!) : null;
  }
  if (b.status == BookStatus.reading) {
    return daysBetween(b.start!, bookDateOf(today));
  }
  return null;
}

/// 有沒有完整的起訖，能畫成時間軸上的一條（閱讀中的畫到今天）。
bool hasFullRange(Book b) =>
    isFullDate(b.start) &&
    (b.status == BookStatus.reading ||
        (b.status == BookStatus.done && isFullDate(b.end)));

/// 一行說明：`3/1–3/14・14 天`、`? – 約 2019 年`、`12/1 開始・第 8 天`。
String bookSpanLabel(Book b, DateTime today) {
  final y = today.year;
  final d = bookDays(b, today);
  switch (b.status) {
    case BookStatus.want:
      return '想讀';
    case BookStatus.reading:
      return isFullDate(b.start)
          ? '${bookDateLabel(b.start, thisYear: y)} 開始・第 $d 天'
          : '開始：${bookDateLabel(b.start, thisYear: y)}・閱讀中';
    case BookStatus.done:
      return '${bookDateLabel(b.start, thisYear: y)}–'
          '${bookDateLabel(b.end, thisYear: y)}'
          '${d == null ? '' : '・$d 天'}';
  }
}

/// 排序用：不記得排最後，只有年份的排在那年的最前面。
String bookDateSortKey(String? s) {
  if (s == null || s == bookDateUnknown) return '0000';
  if (s.length == 4) return '$s-00-00';
  return s;
}

/// 已讀的，最近讀完的在前。
List<Book> doneBooks(List<Book> all) =>
    all.where((b) => b.status == BookStatus.done).toList()..sort(
      (a, b) => bookDateSortKey(b.end).compareTo(bookDateSortKey(a.end)),
    );

/// 閱讀中的，最近開始的在前。
List<Book> readingBooks(List<Book> all) =>
    all.where((b) => b.status == BookStatus.reading).toList()..sort(
      (a, b) => bookDateSortKey(b.start).compareTo(bookDateSortKey(a.start)),
    );

/// 想讀的，照加入的先後（先加的在前）。
List<Book> wantBooks(List<Book> all) =>
    all.where((b) => b.status == BookStatus.want).toList()
      ..sort((a, b) => a.addedAt.compareTo(b.addedAt));

/// 那一年讀完的（只記得年份的也算）。
List<Book> doneInYear(List<Book> all, int year) =>
    doneBooks(all).where((b) => bookYearOf(b.end) == year).toList();

/// 不記得哪一年讀完的。
List<Book> doneUnknownYear(List<Book> all) =>
    doneBooks(all).where((b) => bookYearOf(b.end) == null).toList();

/// 有讀完紀錄的年份，新的在前。
List<int> doneYears(List<Book> all) {
  final ys = <int>{
    for (final b in doneBooks(all))
      if (bookYearOf(b.end) != null) bookYearOf(b.end)!,
  }.toList()..sort((a, b) => b.compareTo(a));
  return ys;
}

/// 某一年的回顧數字。
class BookYearStats {
  BookYearStats(List<Book> all, this.year, DateTime today)
    : done = doneInYear(all, year) {
    timed = [
      for (final b in done)
        if (bookDays(b, today) != null) b,
    ];
    final days = {for (final b in timed) b.id: bookDays(b, today)!};
    avgDays = timed.isEmpty
        ? null
        : (days.values.fold<int>(0, (s, d) => s + d) / timed.length).round();
    final byDays = [...timed]
      ..sort((a, b) => days[a.id]!.compareTo(days[b.id]!));
    fastest = byDays.isEmpty ? null : byDays.first;
    slowest = byDays.length < 2 ? null : byDays.last;
    final rated = done.where((b) => b.rating > 0).toList()
      ..sort((a, b) => b.rating.compareTo(a.rating));
    favorite = rated.isEmpty ? null : rated.first;
    pages = done.fold(0, (s, b) => s + (b.pages ?? 0));
    for (final b in done) {
      if (isFullDate(b.end)) {
        byMonth[parseBookDate(b.end!).month - 1].add(b);
      } else {
        noMonth.add(b);
      }
    }
  }

  final int year;
  final List<Book> done;

  /// 有確切起訖、算得出天數的。
  late final List<Book> timed;
  late final int? avgDays;
  late final Book? fastest;
  late final Book? slowest;
  late final Book? favorite;
  late final int pages;

  /// 1～12 月各自讀完的（索引 0 是 1 月），每月裡最早讀完的在前。
  final byMonth = List.generate(12, (_) => <Book>[]);

  /// 只記得年份、不知道哪個月的。
  final noMonth = <Book>[];
}

/// 某一天在讀的書（月曆的色條）：有完整起訖、那天落在範圍內。
List<Book> readingOn(List<Book> all, String day, DateTime today) {
  final t = bookDateOf(today);
  if (day.compareTo(t) > 0) return const [];
  return [
    for (final b in all)
      if (hasFullRange(b) &&
          b.start!.compareTo(day) <= 0 &&
          (b.status == BookStatus.reading ? t : b.end!).compareTo(day) >= 0)
        b,
  ];
}

/// 閱讀日誌的一筆：哪天開始或讀完哪本。
typedef BookEvent = ({String date, bool isStart, Book book});

/// 某一年的閱讀日誌，新的在前；只收確切日期。
List<BookEvent> bookEventsInYear(List<Book> all, int year) {
  final out = <BookEvent>[];
  for (final b in all) {
    if (b.status == BookStatus.want) continue;
    if (isFullDate(b.start) && bookYearOf(b.start) == year) {
      out.add((date: b.start!, isStart: true, book: b));
    }
    if (b.status == BookStatus.done &&
        isFullDate(b.end) &&
        bookYearOf(b.end) == year) {
      out.add((date: b.end!, isStart: false, book: b));
    }
  }
  out.sort((a, b) {
    final c = b.date.compareTo(a.date);
    if (c != 0) return c;
    // 同一天：讀完排在開始前面（比較晚發生的事在上）。
    return a.isStart == b.isStart ? 0 : (a.isStart ? 1 : -1);
  });
  return out;
}

/// 套用「切換狀態」：切到閱讀中自動記今天開始、切到已讀自動記今天讀完；
/// 已經有的開始日（包括「不記得」）保留。
Book applyBookStatus(Book b, BookStatus s, DateTime today) {
  final t = bookDateOf(today);
  switch (s) {
    case BookStatus.want:
      return b.copyWith(status: s, start: null, end: null);
    case BookStatus.reading:
      return b.copyWith(status: s, start: b.start ?? t, end: null);
    case BookStatus.done:
      return b.copyWith(status: s, start: b.start ?? t, end: t);
  }
}

/// 改一個日期欄；兩頭都是確切日期而讀完比開始早時，把另一頭拉過來。
Book setBookDate(Book b, {required bool isStart, required String? value}) {
  var start = isStart ? value : b.start;
  var end = isStart ? b.end : value;
  if (isFullDate(start) && isFullDate(end) && end!.compareTo(start!) < 0) {
    if (isStart) {
      end = start;
    } else {
      start = end;
    }
  }
  return b.copyWith(start: start, end: end);
}

/// 切換日期欄的寫法（日期／大概年份／不記得），盡量保留原本知道的部分。
String switchBookDateMode(String? current, BookDateMode m, DateTime today) {
  switch (m) {
    case BookDateMode.unknown:
      return bookDateUnknown;
    case BookDateMode.year:
      return (bookYearOf(current) ?? today.year).toString();
    case BookDateMode.date:
      if (isFullDate(current)) return current!;
      final y = bookYearOf(current);
      // 只知道年份就先放那年 1 月 1 日；什麼都不知道（或是今年）就放今天。
      return y == null || y == today.year ? bookDateOf(today) : '$y-01-01';
  }
}
