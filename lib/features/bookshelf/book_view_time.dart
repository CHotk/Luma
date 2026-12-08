import 'package:flutter/material.dart';

import '../../app/app_bottom_nav.dart' show FloatingNavInset;
import '../../app/theme/colors.dart';
import '../../app/theme/spacing.dart';
import '../../app/theme/typography.dart';
import '../../domain/book_dates.dart';
import '../../domain/models/book.dart';
import '../../shared/widgets/glass_card.dart';
import 'book_widgets.dart';

/// ‹ 2026 年 › 那種左右切換列。
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.onPrev,
    required this.onNext,
  });

  final String label;
  final VoidCallback onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: '上一個',
        onPressed: onPrev,
        icon: const Icon(Icons.chevron_left_rounded),
      ),
      Expanded(
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
      ),
      IconButton(
        tooltip: '下一個',
        onPressed: onNext,
        icon: const Icon(Icons.chevron_right_rounded),
      ),
    ],
  );
}

Widget _mini(Book b, double w, BookActions a) => GestureDetector(
  onTap: () => a.open(b),
  child: SizedBox(
    width: w,
    child: BookCover(book: b, showTitle: false, radius: 2),
  ),
);

// ── 分頁 3：閱讀時間軸 ─────────────────────────────────────────

enum _TimeMode { line, cal, want }

/// 分頁 3：閱讀時間軸（設計稿第 3 版）。每本書一條橫條從開始畫到讀完；月曆看
/// 每天在讀哪幾本；日期不完整的畫不成條，另外列出來可以點進去補。
class BookTimelineView extends StatefulWidget {
  const BookTimelineView({
    super.key,
    required this.books,
    required this.today,
    required this.actions,
  });

  final List<Book> books;
  final DateTime today;
  final BookActions actions;

  @override
  State<BookTimelineView> createState() => _BookTimelineViewState();
}

class _BookTimelineViewState extends State<BookTimelineView> {
  _TimeMode _mode = _TimeMode.line;
  late int _year = widget.today.year;
  late DateTime _month = DateTime(widget.today.year, widget.today.month);

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.only(bottom: FloatingNavInset.of(context) + Gap.lg),
    children: [
      SegmentedButton<_TimeMode>(
        segments: const [
          ButtonSegment(value: _TimeMode.line, label: Text('時間軸')),
          ButtonSegment(value: _TimeMode.cal, label: Text('月曆')),
          ButtonSegment(value: _TimeMode.want, label: Text('想讀')),
        ],
        selected: {_mode},
        showSelectedIcon: false,
        onSelectionChanged: (s) => setState(() => _mode = s.first),
      ),
      const SizedBox(height: Gap.sm),
      ...switch (_mode) {
        _TimeMode.line => _line(),
        _TimeMode.cal => _cal(),
        _TimeMode.want => _want(),
      },
    ],
  );

  List<Widget> _line() {
    final all = widget.books;
    final today = widget.today;
    final t = bookDateOf(today);
    final ys = '$_year-01-01';
    final ye = '$_year-12-31';
    final total = daysBetween(ys, ye).toDouble();
    double pos(String d) {
      if (d.compareTo(ys) < 0) return 0;
      if (d.compareTo(ye) > 0) return 1;
      return (daysBetween(ys, d) - 1) / total;
    }

    final rows =
        all
            .where(
              (b) =>
                  hasFullRange(b) &&
                  b.start!.compareTo(ye) <= 0 &&
                  (b.status == BookStatus.reading ? t : b.end!).compareTo(ys) >=
                      0,
            )
            .toList()
          ..sort((a, b) => a.start!.compareTo(b.start!));
    final vague = all
        .where((b) => b.status != BookStatus.want && !hasFullRange(b))
        .toList();
    final events = bookEventsInYear(all, _year);
    final todayPos = _year == today.year ? pos(t) : null;

    return [
      _Stepper(
        label: '$_year 年',
        onPrev: () => setState(() => _year--),
        onNext: _year >= today.year ? null : () => setState(() => _year++),
      ),
      GlassCard(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        child: Column(
          children: [
            Row(
              children: [
                const SizedBox(width: 92),
                for (var m = 1; m <= 12; m++)
                  Expanded(
                    child: Text(
                      '$m',
                      style: const TextStyle(
                        fontSize: 9.5,
                        color: AppColors.ink3,
                      ),
                    ),
                  ),
              ],
            ),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(14),
                child: BookEmpty('這一年沒有完整起訖的閱讀紀錄'),
              ),
            for (final b in rows)
              InkWell(
                onTap: () => widget.actions.open(b),
                child: SizedBox(
                  height: 34,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 92,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 18,
                              child: BookCover(
                                book: b,
                                showTitle: false,
                                radius: 2,
                                shadow: false,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                b.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, c) {
                            final w = c.maxWidth;
                            final l = pos(b.start!);
                            final r =
                                pos(
                                  b.status == BookStatus.reading ? t : b.end!,
                                ) +
                                1 / total;
                            return Stack(
                              children: [
                                for (var m = 0; m < 12; m++)
                                  Positioned(
                                    left: w * m / 12,
                                    top: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 1,
                                      color: AppColors.glassEdge,
                                    ),
                                  ),
                                Positioned(
                                  left: w * l,
                                  width: (w * (r - l)).clamp(5, w).toDouble(),
                                  top: 9,
                                  height: 16,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: bookColor(b),
                                      borderRadius: BorderRadius.circular(6),
                                      border: b.status == BookStatus.reading
                                          ? Border.all(
                                              color: AppColors.bookAccent,
                                              width: 1.5,
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                                if (todayPos != null)
                                  Positioned(
                                    left: w * todayPos,
                                    top: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 2,
                                      color: AppColors.bookToday,
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: Gap.sm),
            Text('條的長度＝開始到讀完；金框＝還在讀；紅線＝今天。重疊＝同時在讀好幾本。', style: AppText.note),
          ],
        ),
      ),
      if (vague.isNotEmpty) ...[
        BookSectionTitle('日期不完整・畫不成條', count: vague.length),
        for (final b in vague)
          _logRow(
            b,
            '?',
            Text(b.title, style: AppText.body),
            '${bookSpanLabel(b, today)}・想起來可以點開補',
          ),
      ],
      const BookSectionTitle('閱讀日誌'),
      if (events.isEmpty) const BookEmpty('這一年沒有紀錄'),
      for (final (i, e) in events.indexed) ...[
        if (i == 0 ||
            events[i - 1].date.substring(0, 7) != e.date.substring(0, 7))
          Padding(
            padding: const EdgeInsets.only(top: Gap.sm, bottom: 2),
            child: Text(
              '${int.parse(e.date.substring(5, 7))} 月',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.ink3,
              ),
            ),
          ),
        _logRow(
          e.book,
          bookDateShort(e.date),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: e.isStart ? '開始讀 ' : '讀完 ',
                  style: TextStyle(
                    color: e.isStart ? AppColors.accent : AppColors.ok,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextSpan(text: e.book.title),
              ],
            ),
            style: AppText.body,
          ),
          e.isStart
              ? null
              : [
                  if (bookDays(e.book, widget.today) != null)
                    '${bookDays(e.book, widget.today)} 天',
                  if (e.book.rating > 0) '★' * e.book.rating,
                ].join('・'),
        ),
      ],
    ];
  }

  Widget _logRow(Book b, String date, Widget title, String? sub) => InkWell(
    onTap: () => widget.actions.open(b),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text(date, textAlign: TextAlign.right, style: AppText.note),
          ),
          const SizedBox(width: Gap.sm),
          SizedBox(
            width: 28,
            child: BookCover(book: b, showTitle: false, radius: 2),
          ),
          const SizedBox(width: Gap.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                if (sub != null && sub.isNotEmpty)
                  Text(sub, style: AppText.note),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> _cal() {
    final all = widget.books;
    final today = widget.today;
    final y = _month.year;
    final m = _month.month;
    final first = DateTime(y, m);
    final n = DateTime(y, m + 1, 0).day;
    final lead = first.weekday % 7; // 星期日開頭
    final inMonth = <Book>{};
    final cells = <Widget>[
      for (final w in '日一二三四五六'.split(''))
        Center(child: Text(w, style: AppText.note)),
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
    ];
    for (var d = 1; d <= n; d++) {
      final ds = bookDateOf(DateTime(y, m, d));
      final on = readingOn(all, ds, today);
      inMonth.addAll(on);
      final fin = on
          .where((b) => b.status == BookStatus.done && b.end == ds)
          .firstOrNull;
      final isToday = ds == bookDateOf(today);
      final future = ds.compareTo(bookDateOf(today)) > 0;
      cells.add(
        Opacity(
          opacity: future ? 0.35 : 1,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppColors.glassFill,
              borderRadius: BorderRadius.circular(8),
              border: isToday
                  ? Border.all(color: AppColors.bookToday, width: 1.5)
                  : null,
            ),
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '$d',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.ink2,
                      ),
                    ),
                    for (final b in on.take(3))
                      Container(
                        height: 4,
                        margin: const EdgeInsets.only(top: 2),
                        decoration: BoxDecoration(
                          color: bookColor(b),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
                if (fin != null)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: _mini(fin, 18, widget.actions),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return [
      _Stepper(
        label: '$y 年 $m 月',
        onPrev: () => setState(() => _month = DateTime(y, m - 1)),
        onNext: DateTime(y, m + 1).isAfter(today)
            ? null
            : () => setState(() => _month = DateTime(y, m + 1)),
      ),
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
        childAspectRatio: 0.62,
        children: cells,
      ),
      const SizedBox(height: Gap.xs),
      Text('色條＝那天在讀哪幾本；有封面＝那天讀完。', style: AppText.note),
      BookSectionTitle('這個月讀過', count: inMonth.length),
      if (inMonth.isEmpty) const BookEmpty('這個月沒讀書'),
      for (final b in inMonth)
        _logRow(
          b,
          '',
          Text(b.title, style: AppText.body),
          bookSpanLabel(b, today),
        ),
    ];
  }

  List<Widget> _want() {
    final w = wantBooks(widget.books);
    return [
      Text('按「開始讀」就記今天開始，跑到時間軸上。', style: AppText.note),
      const SizedBox(height: Gap.sm),
      if (w.isEmpty) const BookEmpty('想讀清單是空的'),
      for (final (i, b) in w.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: () => widget.actions.open(b),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 22,
                child: Text(
                  '${i + 1}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: AppColors.bookAccent,
                  ),
                ),
              ),
              SizedBox(width: 34, child: BookCover(book: b, showTitle: false)),
            ],
          ),
          title: Text(b.title),
          subtitle: Text(
            [
              b.author,
              if (b.pages != null) '${b.pages} 頁',
            ].where((s) => s.isNotEmpty).join('・'),
            style: AppText.note,
          ),
          trailing: FilledButton(
            onPressed: () => widget.actions.quick(b, BookStatus.reading),
            child: const Text('開始讀'),
          ),
        ),
      const SizedBox(height: Gap.sm),
      OutlinedButton.icon(
        onPressed: () => widget.actions.add(BookStatus.want),
        icon: const Icon(Icons.add_rounded),
        label: const Text('加一本想讀'),
      ),
    ];
  }
}

// ── 分頁 4：年度回顧 ───────────────────────────────────────────

/// 分頁 4：年度回顧（設計稿第 4 版）。首頁就是這一年讀完幾本、每個月讀完的
/// 封面疊在一起、最快／最久／最喜歡。
class BookReviewView extends StatefulWidget {
  const BookReviewView({
    super.key,
    required this.books,
    required this.today,
    required this.actions,
  });

  final List<Book> books;
  final DateTime today;
  final BookActions actions;

  @override
  State<BookReviewView> createState() => _BookReviewViewState();
}

class _BookReviewViewState extends State<BookReviewView> {
  late int _year = widget.today.year;

  @override
  Widget build(BuildContext context) {
    final all = widget.books;
    final today = widget.today;
    final s = BookYearStats(all, _year, today);
    final last = doneInYear(all, _year - 1).length;
    final unknown = doneUnknownYear(all);
    Widget fact(String label, Book? b, String Function(Book) sub) => b == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: Gap.sm),
            child: GlassCard(
              onTap: () => widget.actions.open(b),
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  SizedBox(
                    width: 38,
                    child: BookCover(book: b, showTitle: false),
                  ),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.bookAccent,
                          ),
                        ),
                        Text(b.title, style: AppText.label),
                        Text(sub(b), style: AppText.note),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );

    return ListView(
      padding: EdgeInsets.only(bottom: FloatingNavInset.of(context) + Gap.lg),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.card),
            gradient: const LinearGradient(
              colors: [AppColors.bookHeroA, AppColors.bookHeroB],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Stepper(
                label: '$_year 年的閱讀',
                onPrev: () => setState(() => _year--),
                onNext: _year >= today.year
                    ? null
                    : () => setState(() => _year++),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${s.done.length}',
                    style: const TextStyle(
                      fontSize: 60,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Text(
                      '本讀完\n${s.pages > 0 ? '共 ${s.pages} 頁・' : ''}'
                      '${s.avgDays == null ? '平均天數算不出來' : '平均一本 ${s.avgDays} 天'}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.sm),
              Text(
                '${_year - 1} 年讀完 $last 本'
                '${s.done.length - last == 0
                    ? '，一樣多'
                    : s.done.length > last
                    ? '，多了 ${s.done.length - last} 本'
                    : '，少了 ${last - s.done.length} 本'}'
                '${s.done.length != s.timed.length ? '・${s.done.length - s.timed.length} 本日期不完整沒算進平均' : ''}',
                style: const TextStyle(fontSize: 11.5, color: AppColors.ink),
              ),
            ],
          ),
        ),
        const BookSectionTitle('每個月讀完的書'),
        GridView.count(
          crossAxisCount: 6,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 0.55,
          children: [
            for (var m = 0; m < 12; m++)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.glassFill,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.glassEdge),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${m + 1}月${s.byMonth[m].isEmpty ? '' : '・${s.byMonth[m].length}'}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Expanded(
                      child: Wrap(
                        spacing: 2,
                        runSpacing: 2,
                        clipBehavior: Clip.hardEdge,
                        children: [
                          for (final b in s.byMonth[m].reversed)
                            _mini(b, 18, widget.actions),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (s.noMonth.isNotEmpty) ...[
          const SizedBox(height: Gap.sm),
          Text('月份不記得・${s.noMonth.length} 本', style: AppText.note),
          const SizedBox(height: Gap.xs),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [for (final b in s.noMonth) _mini(b, 26, widget.actions)],
          ),
        ],
        if (unknown.isNotEmpty) ...[
          const SizedBox(height: Gap.sm),
          Text('另有 ${unknown.length} 本不記得哪一年讀完：', style: AppText.note),
          const SizedBox(height: Gap.xs),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [for (final b in unknown) _mini(b, 26, widget.actions)],
          ),
        ],
        const BookSectionTitle('這一年的紀錄'),
        if (s.done.isEmpty) const BookEmpty('這一年還沒有讀完的書'),
        fact('⚡ 最快讀完', s.fastest, (b) => bookSpanLabel(b, today)),
        fact('🐢 讀最久', s.slowest, (b) => bookSpanLabel(b, today)),
        fact(
          '❤️ 最喜歡',
          s.favorite,
          (b) => '${'★' * b.rating}・${bookSpanLabel(b, today)}',
        ),
        if (_year == today.year) ...[
          BookSectionTitle('正在讀', count: readingBooks(all).length),
          if (readingBooks(all).isEmpty) const BookEmpty('現在沒在讀的書'),
          for (final b in readingBooks(all))
            Padding(
              padding: const EdgeInsets.only(bottom: Gap.sm),
              child: GlassCard(
                onTap: () => widget.actions.open(b),
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 38,
                      child: BookCover(book: b, showTitle: false),
                    ),
                    const SizedBox(width: Gap.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(b.title, style: AppText.label),
                          Text(bookSpanLabel(b, today), style: AppText.note),
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: b.progress / 100,
                            color: AppColors.bookAccent,
                            backgroundColor: AppColors.glassEdge,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Gap.sm),
                    Text('${b.progress}%', style: AppText.note),
                  ],
                ),
              ),
            ),
          BookSectionTitle('想讀', count: wantBooks(all).length),
          if (wantBooks(all).isEmpty) const BookEmpty('想讀清單是空的'),
          SizedBox(
            height: wantBooks(all).isEmpty ? 0 : 168,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final b in wantBooks(all))
                  Padding(
                    padding: const EdgeInsets.only(right: Gap.md),
                    child: SizedBox(
                      width: 74,
                      child: Column(
                        children: [
                          GestureDetector(
                            onTap: () => widget.actions.open(b),
                            child: BookCover(book: b),
                          ),
                          TextButton(
                            onPressed: () =>
                                widget.actions.quick(b, BookStatus.reading),
                            child: const Text(
                              '開始讀',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
