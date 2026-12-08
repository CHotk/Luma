import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/colors.dart';
import '../../app/theme/spacing.dart';
import '../../domain/book_dates.dart';
import '../../domain/models/book.dart';
import '../../shared/widgets/ambient_background.dart';
import '../../shared/widgets/app_side_drawer.dart';
import '../../shared/widgets/app_top_bar.dart';
import 'book_sheets.dart';
import 'book_view_flow.dart';
import 'book_view_shelf.dart';
import 'book_view_time.dart';
import 'book_widgets.dart';

/// 書櫃的五個分頁，順序＝設計稿的第 1～5 版。
enum BookshelfTab {
  grid('格狀', Icons.grid_view_rounded),
  shelf('書櫃', Icons.shelves),
  timeline('時間軸', Icons.timeline_rounded),
  review('回顧', Icons.emoji_events_outlined),
  flow('封面流', Icons.view_carousel_outlined);

  const BookshelfTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// 書櫃（2026-12-08）：記想讀、閱讀中、已讀的書，開始／讀完日期（可填大概
/// 年份或不記得），封面圖。設計稿五版
/// `design-history/書櫃功能設計/2026-12-08_書櫃功能五種設計.html` 使用者說
/// 「一到五版都做，用不同分頁切換，但資料來源都一樣」，所以五個分頁只是五種
/// 顯示方式，資料全部來自 [bookRepositoryProvider] 這一份；在哪個分頁新增、
/// 改日期，其他分頁都同時看得到。
class BookshelfPage extends ConsumerStatefulWidget {
  const BookshelfPage({super.key, this.initialTab = BookshelfTab.grid});

  final BookshelfTab initialTab;

  @override
  ConsumerState<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends ConsumerState<BookshelfPage> {
  List<Book> _books = const [];
  bool _loaded = false;
  late BookshelfTab _tab = widget.initialTab;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await ref.read(bookRepositoryProvider).loadAll();
    if (mounted) {
      setState(() {
        _books = all;
        _loaded = true;
      });
    }
  }

  late final _actions = BookActions(
    open: (b) => showBookDetail(context, b, onChanged: _load),
    add: (s) => showBookAdd(context, status: s, onChanged: _load),
    quick: (b, s) async {
      final saved = await ref
          .read(bookRepositoryProvider)
          .save(applyBookStatus(b, s, DateTime.now()));
      await _load();
      // 讀完了就打開詳情，順手評分、寫心得。
      if (s == BookStatus.done && mounted) {
        await showBookDetail(context, saved, onChanged: _load);
      }
    },
  );

  @override
  Widget build(BuildContext context) {
    // 同步下載到新資料會 bump 這個，重讀一次。
    ref.listen<int>(dataRevisionProvider, (_, _) => _load());
    final today = DateTime.now();
    return Scaffold(
      drawer: const AppSideDrawer(),
      body: AmbientBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.screenSide),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: Gap.sm),
                AppTopBar(
                  title: '書櫃',
                  titleIcon: Icons.auto_stories_outlined,
                  titleIconColor: AppColors.bookAccent,
                  showBack: false,
                  actions: [
                    IconButton(
                      onPressed: () => _actions.add(BookStatus.want),
                      icon: const Icon(Icons.add_rounded, size: 24),
                      color: AppColors.bookAccent,
                      tooltip: '新增一本書',
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.sm),
                // 五個分頁平分一整排，手機上不用左右滑就看得到全部。
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: AppColors.glassFill,
                    borderRadius: BorderRadius.circular(Radii.button),
                    border: Border.all(color: AppColors.glassEdge),
                  ),
                  child: Row(
                    children: [
                      for (final t in BookshelfTab.values)
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() => _tab = t),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              decoration: BoxDecoration(
                                color: _tab == t
                                    ? AppColors.bookAccent
                                    : AppColors.bookSpineClear,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    t.icon,
                                    size: 18,
                                    color: _tab == t
                                        ? AppColors.bookAccentInk
                                        : AppColors.ink2,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    t.label,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: _tab == t
                                          ? AppColors.bookAccentInk
                                          : AppColors.ink2,
                                      fontWeight: _tab == t
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: Gap.md),
                Expanded(
                  child: !_loaded
                      ? const Center(
                          child: CircularProgressIndicator.adaptive(),
                        )
                      : switch (_tab) {
                          BookshelfTab.grid => BookGridView(
                            books: _books,
                            today: today,
                            actions: _actions,
                          ),
                          BookshelfTab.shelf => BookShelfView(
                            books: _books,
                            today: today,
                            actions: _actions,
                          ),
                          BookshelfTab.timeline => BookTimelineView(
                            books: _books,
                            today: today,
                            actions: _actions,
                          ),
                          BookshelfTab.review => BookReviewView(
                            books: _books,
                            today: today,
                            actions: _actions,
                          ),
                          BookshelfTab.flow => BookFlowView(
                            books: _books,
                            today: today,
                            actions: _actions,
                          ),
                        },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
