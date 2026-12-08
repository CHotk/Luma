import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_bottom_nav.dart' show FloatingNavInset;
import '../../app/theme/colors.dart';
import '../../app/theme/spacing.dart';
import '../../app/theme/typography.dart';
import '../../domain/book_dates.dart';
import '../../domain/models/book.dart';
import 'book_widgets.dart';

enum _FlowMode { now, wall }

/// 分頁 5：沉浸封面流（設計稿第 5 版）。正在讀的書用 3D 封面排開、左右滑切換，
/// 背景光跟著那本書的顏色；下面是接下來想讀、最近讀完；「書牆」把所有封面拼起來。
class BookFlowView extends StatefulWidget {
  const BookFlowView({
    super.key,
    required this.books,
    required this.today,
    required this.actions,
  });

  final List<Book> books;
  final DateTime today;
  final BookActions actions;

  @override
  State<BookFlowView> createState() => _BookFlowViewState();
}

class _BookFlowViewState extends State<BookFlowView> {
  _FlowMode _mode = _FlowMode.now;
  BookStatus? _wallFilter;
  final _pc = PageController(viewportFraction: 0.5);
  int _index = 0;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.only(bottom: FloatingNavInset.of(context) + Gap.lg),
    children: [
      SegmentedButton<_FlowMode>(
        segments: const [
          ButtonSegment(value: _FlowMode.now, label: Text('正在讀')),
          ButtonSegment(value: _FlowMode.wall, label: Text('書牆')),
        ],
        selected: {_mode},
        showSelectedIcon: false,
        onSelectionChanged: (s) => setState(() => _mode = s.first),
      ),
      const SizedBox(height: Gap.md),
      ...(_mode == _FlowMode.now ? _now() : _wall()),
    ],
  );

  List<Widget> _now() {
    final all = widget.books;
    final today = widget.today;
    final reading = readingBooks(all);
    final idx = reading.isEmpty ? 0 : _index.clamp(0, reading.length - 1);
    final cur = reading.isEmpty ? null : reading[idx];
    return [
      if (cur == null)
        const BookEmpty('現在沒有在讀的書\n從下面「接下來想讀」挑一本開始吧')
      else
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.card),
            gradient: RadialGradient(
              center: Alignment.topCenter,
              radius: 1.1,
              colors: [
                bookColor(cur).withValues(alpha: 0.7),
                AppColors.bookSpineClear,
              ],
            ),
          ),
          child: Column(
            children: [
              SizedBox(
                height: 270,
                child: PageView.builder(
                  controller: _pc,
                  itemCount: reading.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (_, i) => AnimatedBuilder(
                    animation: _pc,
                    builder: (_, child) {
                      final page = _pc.hasClients && _pc.position.haveDimensions
                          ? _pc.page ?? idx.toDouble()
                          : idx.toDouble();
                      final o = (i - page).clamp(-1.5, 1.5);
                      return Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0012)
                          ..rotateY(-o * math.pi / 4.5)
                          ..scaleByDouble(
                            1 - o.abs() * 0.22,
                            1 - o.abs() * 0.22,
                            1,
                            1,
                          ),
                        child: Opacity(
                          opacity: (1 - o.abs() * 0.4).clamp(0.3, 1),
                          child: child,
                        ),
                      );
                    },
                    child: GestureDetector(
                      onTap: () => i == idx
                          ? widget.actions.open(reading[i])
                          : _pc.animateToPage(
                              i,
                              duration: const Duration(milliseconds: 350),
                              curve: Curves.easeOut,
                            ),
                      child: Center(
                        child: SizedBox(
                          width: 160,
                          child: BookCover(book: reading[i]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Gap.sm),
              Text(
                cur.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: AppColors.ink,
                ),
              ),
              if (cur.author.isNotEmpty)
                Text(cur.author, style: AppText.bodyDim),
              Padding(
                padding: const EdgeInsets.fromLTRB(30, 10, 30, 4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: cur.progress / 100,
                    minHeight: 6,
                    color: AppColors.bookAccent,
                    backgroundColor: AppColors.glassEdge,
                  ),
                ),
              ),
              Text(
                '${cur.progress}%・${bookSpanLabel(cur, today)}'
                '${reading.length > 1 ? '・左右滑切換（${idx + 1}/${reading.length}）' : ''}',
                textAlign: TextAlign.center,
                style: AppText.note,
              ),
              const SizedBox(height: Gap.md),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => widget.actions.open(cur),
                      child: const Text('更新進度'),
                    ),
                  ),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: FilledButton(
                      onPressed: () =>
                          widget.actions.quick(cur, BookStatus.done),
                      child: const Text('✓ 讀完了'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      BookSectionTitle(
        '接下來想讀',
        count: wantBooks(all).length,
        action: '書牆 ›',
        onAction: () => setState(() {
          _mode = _FlowMode.wall;
          _wallFilter = BookStatus.want;
        }),
      ),
      _row([
        for (final b in wantBooks(all))
          _tile(
            b,
            TextButton(
              onPressed: () => widget.actions.quick(b, BookStatus.reading),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: const Text('▶ 開始', style: TextStyle(fontSize: 12)),
            ),
          ),
        _addTile(),
      ]),
      BookSectionTitle(
        '最近讀完',
        count: doneBooks(all).length,
        action: '書牆 ›',
        onAction: () => setState(() {
          _mode = _FlowMode.wall;
          _wallFilter = BookStatus.done;
        }),
      ),
      if (doneBooks(all).isEmpty) const BookEmpty('還沒有讀完的書'),
      if (doneBooks(all).isNotEmpty)
        _row([
          for (final b in doneBooks(all).take(10))
            _tile(
              b,
              Text(
                '${bookDateLabel(b.start, thisYear: today.year)}–${bookDateLabel(b.end, thisYear: today.year)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.note,
              ),
            ),
        ]),
    ];
  }

  Widget _row(List<Widget> children) => SizedBox(
    height: 212,
    child: ListView(scrollDirection: Axis.horizontal, children: children),
  );

  Widget _tile(Book b, Widget below) => Padding(
    padding: const EdgeInsets.only(right: Gap.md),
    child: SizedBox(
      width: 96,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => widget.actions.open(b),
            child: BookCover(book: b),
          ),
          const SizedBox(height: 4),
          Text(
            b.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          below,
        ],
      ),
    ),
  );

  Widget _addTile() => SizedBox(
    width: 96,
    child: Column(
      children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: InkWell(
            onTap: () => widget.actions.add(BookStatus.want),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.glassEdge, width: 1.5),
              ),
              child: const Icon(
                Icons.add_rounded,
                color: AppColors.ink3,
                size: 28,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  List<Widget> _wall() {
    final all = widget.books;
    final today = widget.today;
    final list = switch (_wallFilter) {
      null => [...readingBooks(all), ...doneBooks(all), ...wantBooks(all)],
      BookStatus.reading => readingBooks(all),
      BookStatus.done => doneBooks(all),
      BookStatus.want => wantBooks(all),
    };
    return [
      Wrap(
        spacing: 6,
        children: [
          for (final (s, l) in const [
            (null, '全部'),
            (BookStatus.reading, '閱讀中'),
            (BookStatus.done, '讀完'),
            (BookStatus.want, '想讀'),
          ])
            ChoiceChip(
              label: Text(l),
              selected: _wallFilter == s,
              showCheckmark: false,
              selectedColor: AppColors.bookAccent.withValues(alpha: 0.35),
              onSelected: (_) => setState(() => _wallFilter = s),
            ),
        ],
      ),
      const SizedBox(height: Gap.md),
      if (list.isEmpty) const BookEmpty('這裡還沒有書'),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
        childAspectRatio: 2 / 3,
        children: [
          for (final b in list)
            GestureDetector(
              onTap: () => widget.actions.open(b),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Opacity(
                    opacity: b.status == BookStatus.want ? 0.45 : 1,
                    child: BookCover(book: b, radius: 0, shadow: false),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(6, 18, 6, 5),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            AppColors.bookSpineClear,
                            AppColors.bookShadow,
                          ],
                        ),
                      ),
                      child: Text(
                        switch (b.status) {
                          BookStatus.done =>
                            '${bookDateLabel(b.start, thisYear: today.year)}–${bookDateLabel(b.end, thisYear: today.year)}'
                                '${bookDays(b, today) == null ? '' : '\n${bookDays(b, today)} 天'}'
                                '${b.rating > 0 ? ' ${'★' * b.rating}' : ''}',
                          BookStatus.reading =>
                            '讀到 ${b.progress}%\n${bookDays(b, today) == null ? '開始日不明' : '第 ${bookDays(b, today)} 天'}',
                          BookStatus.want => '想讀・${b.title}',
                        },
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.ink,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ];
  }
}
