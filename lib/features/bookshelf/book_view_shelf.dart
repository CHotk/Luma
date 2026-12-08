import 'package:flutter/material.dart';

import '../../app/app_bottom_nav.dart' show FloatingNavInset;
import '../../app/theme/colors.dart';
import '../../app/theme/spacing.dart';
import '../../app/theme/typography.dart';
import '../../domain/book_dates.dart';
import '../../domain/models/book.dart';
import 'book_widgets.dart';

/// 分頁 1：書櫃格狀（設計稿第 1 版，主流做法，像 Goodreads／讀墨）。
/// 上面切狀態，封面排三欄；已讀可以排序，可以搜尋書名作者。
class BookGridView extends StatefulWidget {
  const BookGridView({
    super.key,
    required this.books,
    required this.today,
    required this.actions,
  });

  final List<Book> books;
  final DateTime today;
  final BookActions actions;

  @override
  State<BookGridView> createState() => _BookGridViewState();
}

enum _Sort { recent, rating, title }

class _BookGridViewState extends State<BookGridView> {
  BookStatus? _filter;
  _Sort _sort = _Sort.recent;
  String _q = '';

  bool _match(Book b) {
    final q = _q.trim().toLowerCase();
    return q.isEmpty || '${b.title} ${b.author}'.toLowerCase().contains(q);
  }

  List<Book> _sorted(List<Book> list) => switch (_sort) {
    _Sort.recent => list,
    _Sort.rating => [...list]..sort((a, b) => b.rating.compareTo(a.rating)),
    _Sort.title => [...list]..sort((a, b) => a.title.compareTo(b.title)),
  };

  @override
  Widget build(BuildContext context) {
    final all = widget.books;
    final reading = readingBooks(all).where(_match).toList();
    final want = wantBooks(all).where(_match).toList();
    final done = _sorted(doneBooks(all).where(_match).toList());
    int count(BookStatus? s) =>
        s == null ? all.length : all.where((b) => b.status == s).length;
    return ListView(
      padding: EdgeInsets.only(bottom: FloatingNavInset.of(context) + Gap.lg),
      children: [
        TextField(
          decoration: const InputDecoration(
            isDense: true,
            prefixIcon: Icon(Icons.search_rounded, size: 20),
            hintText: '搜尋書名、作者',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => setState(() => _q = v),
        ),
        const SizedBox(height: Gap.sm),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (s, l) in const [
              (null, '全部'),
              (BookStatus.reading, '閱讀中'),
              (BookStatus.want, '想讀'),
              (BookStatus.done, '已讀'),
            ])
              ChoiceChip(
                label: Text('$l ${count(s)}'),
                selected: _filter == s,
                showCheckmark: false,
                selectedColor: AppColors.bookAccent.withValues(alpha: 0.35),
                onSelected: (_) => setState(() => _filter = s),
              ),
          ],
        ),
        if (_filter == BookStatus.done) ...[
          const SizedBox(height: Gap.sm),
          Wrap(
            spacing: 6,
            children: [
              for (final (s, l) in const [
                (_Sort.recent, '最近讀完'),
                (_Sort.rating, '評分'),
                (_Sort.title, '書名'),
              ])
                ChoiceChip(
                  label: Text(l, style: const TextStyle(fontSize: 12)),
                  selected: _sort == s,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _sort = s),
                ),
            ],
          ),
        ],
        if (_filter == null) ...[
          BookSectionTitle(
            '閱讀中',
            count: reading.length,
            action: '全部 ›',
            onAction: () => setState(() => _filter = BookStatus.reading),
          ),
          _grid(reading, '沒有在讀的書'),
          BookSectionTitle(
            '想讀',
            count: want.length,
            action: '全部 ›',
            onAction: () => setState(() => _filter = BookStatus.want),
          ),
          _grid(want, '想讀清單是空的，按右上角 ＋ 加一本'),
          BookSectionTitle(
            '已讀',
            count: done.length,
            action: '全部 ›',
            onAction: () => setState(() => _filter = BookStatus.done),
          ),
          _grid(done.take(6).toList(), '還沒有讀完的書'),
        ] else ...[
          const SizedBox(height: Gap.md),
          _grid(switch (_filter!) {
            BookStatus.reading => reading,
            BookStatus.want => want,
            BookStatus.done => done,
          }, _q.isEmpty ? '這裡還沒有書' : '找不到「$_q」'),
        ],
      ],
    );
  }

  Widget _grid(List<Book> list, String empty) {
    if (list.isEmpty) return BookEmpty(empty);
    return LayoutBuilder(
      builder: (_, c) {
        final w = (c.maxWidth - 2 * Gap.md) / 3;
        return Wrap(
          spacing: Gap.md,
          runSpacing: Gap.lg,
          children: [for (final b in list) SizedBox(width: w, child: _item(b))],
        );
      },
    );
  }

  Widget _item(Book b) {
    final today = widget.today;
    return GestureDetector(
      onTap: () => widget.actions.open(b),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              BookCover(book: b),
              if (b.status == BookStatus.reading)
                Positioned(top: 5, right: 5, child: _Badge('${b.progress}%')),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            b.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
              height: 1.3,
            ),
          ),
          if (b.status == BookStatus.reading) ...[
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: b.progress / 100,
                minHeight: 4,
                color: AppColors.bookAccent,
                backgroundColor: AppColors.glassEdge,
              ),
            ),
            Text(
              bookDays(b, today) == null
                  ? '開始日不明'
                  : '第 ${bookDays(b, today)} 天',
              style: AppText.note,
            ),
          ] else if (b.status == BookStatus.done) ...[
            if (b.rating > 0) BookStars(rating: b.rating, size: 11),
            Text(
              '${bookDateLabel(b.start, thisYear: today.year)}–'
              '${bookDateLabel(b.end, thisYear: today.year)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.note,
            ),
          ] else
            Text(
              b.author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.note,
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: AppColors.bookShadow,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w800,
        color: AppColors.ink,
      ),
    ),
  );
}

// ── 分頁 2：木頭書櫃 ───────────────────────────────────────────

enum _ShelfMode { cover, spine, card }

/// 分頁 2：擬真木頭書櫃（設計稿第 2 版）。一層架子＝一種狀態，讀完的每年
/// 一層，年份不記得的另一層；可切書脊朝外、借閱卡。
class BookShelfView extends StatefulWidget {
  const BookShelfView({
    super.key,
    required this.books,
    required this.today,
    required this.actions,
  });

  final List<Book> books;
  final DateTime today;
  final BookActions actions;

  @override
  State<BookShelfView> createState() => _BookShelfViewState();
}

class _BookShelfViewState extends State<BookShelfView> {
  _ShelfMode _mode = _ShelfMode.cover;

  @override
  Widget build(BuildContext context) {
    final all = widget.books;
    final y = widget.today.year;
    final years = doneYears(all);
    final shelves = <(String, List<Book>, BookStatus?)>[
      ('閱讀中', readingBooks(all), BookStatus.reading),
      ('想讀', wantBooks(all), BookStatus.want),
      // 今年那層就算空的也擺出來，才有地方按 ＋。
      if (!years.contains(y)) ('$y 讀完', const [], BookStatus.done),
      for (final yr in years)
        ('$yr 讀完', doneInYear(all, yr), yr == y ? BookStatus.done : null),
      if (doneUnknownYear(all).isNotEmpty)
        ('年份不記得', doneUnknownYear(all), null),
    ];
    return ListView(
      padding: EdgeInsets.only(bottom: FloatingNavInset.of(context) + Gap.lg),
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final (m, l) in const [
              (_ShelfMode.cover, '封面朝外'),
              (_ShelfMode.spine, '書脊朝外'),
              (_ShelfMode.card, '借閱卡'),
            ])
              ChoiceChip(
                label: Text(l),
                selected: _mode == m,
                showCheckmark: false,
                selectedColor: AppColors.bookAccent.withValues(alpha: 0.35),
                onSelected: (_) => setState(() => _mode = m),
              ),
          ],
        ),
        const SizedBox(height: Gap.xs),
        Text(switch (_mode) {
          _ShelfMode.cover => '紅緞帶＝讀完那天・金書籤越長＝讀得越多',
          _ShelfMode.spine => '書越厚書脊越寬',
          _ShelfMode.card => '像圖書館書背後那張卡：借出＝開始讀、歸還＝讀完',
        }, style: AppText.note),
        const SizedBox(height: Gap.md),
        if (_mode == _ShelfMode.card)
          ..._card(all)
        else
          for (final (name, list, addAs) in shelves) _shelf(name, list, addAs),
      ],
    );
  }

  Widget _shelf(String name, List<Book> list, BookStatus? addAs) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            '$name  ${list.length} 本',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
              color: AppColors.ink2,
            ),
          ),
        ),
        Container(
          height: 150,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.bookShelfInsideTop,
                AppColors.bookShelfInsideBottom,
              ],
            ),
          ),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
            children: [
              for (final b in list)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: _mode == _ShelfMode.spine ? _spine(b) : _standing(b),
                ),
              if (addAs != null)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6, bottom: 2),
                    child: InkWell(
                      onTap: () => widget.actions.add(addAs),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 58,
                        height: 92,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: AppColors.bookAccent.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                        child: const Icon(
                          Icons.add_rounded,
                          color: AppColors.bookAccent,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Container(
          height: 14,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.bookPlankTop,
                AppColors.bookPlankMid,
                AppColors.bookPlankBottom,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.bookShadow,
                blurRadius: 10,
                offset: Offset(0, 6),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _standing(Book b) => Padding(
    padding: const EdgeInsets.only(right: 9),
    child: GestureDetector(
      onTap: () => widget.actions.open(b),
      child: SizedBox(
        width: 74,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            BookCover(book: b),
            if (b.status == BookStatus.reading)
              Positioned(
                top: -8,
                left: 8,
                child: Container(
                  width: 11,
                  height: 18 + b.progress / 3,
                  color: AppColors.bookAccent,
                ),
              ),
            if (b.status == BookStatus.done)
              Positioned(
                bottom: 2,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(4, 1, 4, 2),
                  color: AppColors.bookRibbon,
                  child: Text(
                    bookDateShort(b.end),
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: AppColors.bookRibbonInk,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _spine(Book b) {
    final p = (b.pages ?? 300).toDouble();
    final h = (96 + p / 22).clamp(96, 132).toDouble();
    final w = (p / 13).clamp(24, 44).toDouble();
    return Padding(
      padding: const EdgeInsets.only(right: 3),
      child: GestureDetector(
        onTap: () => widget.actions.open(b),
        child: Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: bookColor(b),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: RotatedBox(
            quarterTurns: 1,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    b.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                Text(
                  b.status == BookStatus.done
                      ? bookDateShort(b.end)
                      : b.status == BookStatus.reading
                      ? '${b.progress}%'
                      : '',
                  style: const TextStyle(fontSize: 9, color: AppColors.ink2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _card(List<Book> all) {
    final y = widget.today.year;
    final rows = all.where((b) => b.status != BookStatus.want).toList()
      ..sort((a, b) {
        String k(Book x) =>
            bookDateSortKey(x.start == bookDateUnknown ? x.end : x.start);
        return k(b).compareTo(k(a));
      });
    Widget stamp(String text, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        border: Border.all(color: c, width: 1.3),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: c),
      ),
    );
    const cell = TextStyle(fontSize: 11.5, color: AppColors.bookCardInk);
    return [
      Container(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
        decoration: BoxDecoration(
          color: AppColors.bookCardPaper,
          borderRadius: BorderRadius.circular(4),
          boxShadow: const [
            BoxShadow(
              color: AppColors.bookShadow,
              blurRadius: 18,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          children: [
            const Text(
              '讀 書 卡',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                letterSpacing: 4,
                color: AppColors.bookStampRed,
              ),
            ),
            const SizedBox(height: Gap.sm),
            Row(
              children: const [
                Expanded(flex: 5, child: Text('書名', style: cell)),
                Expanded(
                  flex: 3,
                  child: Text('借出', style: cell, textAlign: TextAlign.center),
                ),
                Expanded(
                  flex: 3,
                  child: Text('歸還', style: cell, textAlign: TextAlign.center),
                ),
                Expanded(
                  flex: 1,
                  child: Text('天', style: cell, textAlign: TextAlign.center),
                ),
              ],
            ),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text('還沒有借出過的書', style: cell),
              ),
            for (final b in rows)
              InkWell(
                onTap: () => widget.actions.open(b),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: AppColors.bookCardLine),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Text(
                          b.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: cell,
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Center(
                          child: stamp(
                            bookDateLabel(b.start, thisYear: y),
                            AppColors.bookStampBlue,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Center(
                          child: b.status == BookStatus.done
                              ? stamp(
                                  bookDateLabel(b.end, thisYear: y),
                                  AppColors.bookStampRed,
                                )
                              : const Text('讀中', style: cell),
                        ),
                      ),
                      Expanded(
                        flex: 1,
                        child: Text(
                          bookDays(b, widget.today) == null
                              ? '?'
                              : '${bookDays(b, widget.today)}',
                          textAlign: TextAlign.center,
                          style: cell,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      BookSectionTitle('還沒借出（想讀）', count: wantBooks(all).length),
      if (wantBooks(all).isEmpty) const BookEmpty('想讀清單是空的'),
      for (final b in wantBooks(all))
        ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: () => widget.actions.open(b),
          leading: SizedBox(
            width: 38,
            child: BookCover(book: b, showTitle: false),
          ),
          title: Text(b.title),
          subtitle: Text(b.author, style: AppText.note),
          trailing: FilledButton(
            onPressed: () => widget.actions.quick(b, BookStatus.reading),
            child: const Text('借出'),
          ),
        ),
    ];
  }
}
