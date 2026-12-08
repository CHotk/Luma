import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lume/app/providers.dart';
import 'package:lume/data/repositories/book_repository.dart';
import 'package:lume/data/services/book_search_service.dart';
import 'package:lume/domain/book_dates.dart';
import 'package:lume/domain/models/book.dart';
import 'package:lume/features/bookshelf/book_widgets.dart';
import 'package:lume/features/bookshelf/bookshelf_page.dart';

import '../../support/poke.dart';

class _FakeSearch extends BookSearchService {
  _FakeSearch({this.fail = false});
  final bool fail;
  final asked = <String>[];

  @override
  Future<List<BookSearchHit>> search(String query) async {
    asked.add(query);
    if (fail) throw Exception('offline');
    if (query == '錯') throw BookSearchException('搜尋失敗（500）');
    if (query == '沒有') return const [];
    return [
      (
        title: '移動迷宮',
        author: 'James Dashner',
        pages: 375,
        coverUrl: 'https://x/c.jpg',
      ),
      (title: '被討厭的勇氣', author: '', pages: null, coverUrl: null),
    ];
  }
}

/// 書櫃（2026-12-08）：五個分頁（格狀、木頭書櫃、時間軸、年度回顧、封面流）共用一份書單；
/// 點書看詳情改狀態、日期（日期／大概年份／不記得）、評分、進度、心得、封面、書名；
/// 新增（搜尋帶封面、手動、搜尋失敗）；快速開始讀／讀完了；390 寬不超出。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(rootBundle.clear);

  const size = Size(390, 2600);
  final now = DateTime.now();
  final today = bookDateOf(now);
  String ago(int d) => bookDateOf(now.subtract(Duration(days: d)));

  Uint8List png() =>
      Uint8List.fromList(img.encodePng(img.Image(width: 500, height: 750)));

  /// 塞一份書單：讀完的（完整日期、只有年份、都不記得、去年）、在讀的、想讀的。
  Future<MemoryStore> seed(WidgetTester tester) async {
    final store = MemoryStore();
    await tester.runAsync(() async {
      final repo = BookRepository(store);
      Future<void> add(Book b) => repo.save(b);
      final t0 = DateTime(2026);
      await add(
        Book(
          id: 'd1',
          title: '原子習慣',
          author: 'James Clear',
          status: BookStatus.done,
          start: ago(30),
          end: ago(20),
          rating: 5,
          pages: 320,
          addedAt: t0,
          coverUrl: 'https://covers/x.jpg',
        ),
      );
      await add(
        Book(
          id: 'd2',
          title: '小王子',
          author: '聖修伯里',
          status: BookStatus.done,
          start: ago(12),
          end: ago(10),
          rating: 4,
          pages: 96,
          addedAt: t0,
        ),
      );
      await add(
        Book(
          id: 'd3',
          title: '解憂雜貨店',
          author: '東野圭吾',
          status: BookStatus.done,
          start: '?',
          end: '2019',
          rating: 5,
          addedAt: t0,
        ),
      );
      await add(
        Book(
          id: 'd4',
          title: '傲慢與偏見',
          status: BookStatus.done,
          start: '?',
          end: '?',
          addedAt: t0,
        ),
      );
      await add(
        Book(
          id: 'd5',
          title: '麥田捕手',
          status: BookStatus.done,
          start: '${now.year - 1}-11-15',
          end: '${now.year - 1}-12-01',
          rating: 3,
          addedAt: t0,
        ),
      );
      await add(
        Book(
          id: 'd6',
          title: '今年只記得年',
          status: BookStatus.done,
          start: '?',
          end: '${now.year}',
          addedAt: t0,
        ),
      );
      await add(
        Book(
          id: 'r1',
          title: '沙丘',
          author: 'Frank Herbert',
          status: BookStatus.reading,
          start: ago(40),
          progress: 62,
          pages: 896,
          addedAt: t0,
        ),
      );
      await add(
        Book(
          id: 'r2',
          title: '三體',
          author: '劉慈欣',
          status: BookStatus.reading,
          start: ago(5),
          progress: 35,
          addedAt: t0,
        ),
      );
      await add(
        Book(
          id: 'r3',
          title: '舊時開始',
          status: BookStatus.reading,
          start: '2019',
          addedAt: t0,
        ),
      );
      await add(
        Book(
          id: 'w1',
          title: '大亨小傳',
          author: 'Fitzgerald',
          addedAt: DateTime(2026, 1, 1),
          coverBase64: 'bm90IGFuIGltYWdl',
        ),
      );
      await add(
        Book(
          id: 'w2',
          title: '精實創業',
          author: 'Eric Ries',
          pages: 336,
          addedAt: DateTime(2026, 2, 1),
        ),
      );
    });
    return store;
  }

  Future<List<Book>> books(WidgetTester tester, MemoryStore s) async =>
      (await tester.runAsync(() => BookRepository(s).loadAll()))!;

  late _FakeSearch search;
  late List<Uint8List?> pickQueue;

  Future<void> open(
    WidgetTester tester,
    MemoryStore store, {
    BookshelfTab tab = BookshelfTab.grid,
    bool failSearch = false,
  }) async {
    search = _FakeSearch(fail: failSearch);
    pickQueue = [];
    await pumpPage(
      tester,
      store,
      () => BookshelfPage(initialTab: tab),
      size: size,
      overrides: [
        bookSearchServiceProvider.overrideWithValue(search),
        bookCoverPickerProvider.overrideWithValue(
          () async => pickQueue.isEmpty ? null : pickQueue.removeAt(0),
        ),
      ],
    );
    await settle(tester, 4);
  }

  Future<void> tapText(WidgetTester tester, String text, {int i = 0}) async {
    final f = find.text(text);
    await tester.ensureVisible(f.at(i));
    await tester.pump();
    await tester.tap(f.at(i), warnIfMissed: false);
    await settle(tester, 4);
  }

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(of: find.byType(InkWell), matching: find.text(label)).first);
    await settle(tester, 3);
  }

  testWidgets('沒有書：五個分頁都顯示空的提示、不會壞', (tester) async {
    await open(tester, MemoryStore());
    expect(find.text('沒有在讀的書'), findsOneWidget);
    expect(find.text('想讀清單是空的，按右上角 ＋ 加一本'), findsOneWidget);
    await tab(tester, '書櫃');
    expect(find.text('${now.year} 讀完  0 本'), findsOneWidget);
    await tapText(tester, '借閱卡');
    expect(find.text('還沒有借出過的書'), findsOneWidget);
    await tab(tester, '時間軸');
    expect(find.text('這一年沒有完整起訖的閱讀紀錄'), findsOneWidget);
    expect(find.text('這一年沒有紀錄'), findsOneWidget);
    await tapText(tester, '月曆');
    expect(find.text('這個月沒讀書'), findsOneWidget);
    await tapText(tester, '想讀');
    expect(find.text('想讀清單是空的'), findsOneWidget);
    await tab(tester, '回顧');
    expect(find.text('這一年還沒有讀完的書'), findsOneWidget);
    expect(find.text('現在沒在讀的書'), findsOneWidget);
    await tab(tester, '封面流');
    expect(find.textContaining('現在沒有在讀的書'), findsOneWidget);
    expect(find.text('還沒有讀完的書'), findsOneWidget);
    await tapText(tester, '書牆');
    expect(find.text('這裡還沒有書'), findsOneWidget);
  });

  testWidgets('格狀：分區、篩選、排序、搜尋', (tester) async {
    await open(tester, await seed(tester));
    expect(find.text('全部 11'), findsOneWidget);
    expect(find.text('62%'), findsOneWidget);
    expect(find.text('開始日不明'), findsOneWidget); // 舊時開始
    await tapText(tester, '全部 ›', i: 2);
    expect(find.text('已讀 6'), findsOneWidget);
    for (final s in ['評分', '書名', '最近讀完']) {
      await tapText(tester, s);
    }
    await tester.enterText(find.byType(TextField), '雜貨');
    await settle(tester, 2);
    expect(find.text('解憂雜貨店'), findsWidgets);
    expect(find.text('小王子'), findsNothing);
    await tester.enterText(find.byType(TextField), '沒這本');
    await settle(tester, 2);
    expect(find.text('找不到「沒這本」'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.widgetWithText(ChoiceChip, '全部 11'));
    await settle(tester, 2);
    await tapText(tester, '全部 ›', i: 0);
    expect(find.text('閱讀中 3'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '全部 11'));
    await settle(tester, 2);
    await tapText(tester, '全部 ›', i: 1);
    expect(find.text('大亨小傳'), findsWidgets);
    await tester.tap(find.widgetWithText(ChoiceChip, '想讀 2'));
    await tester.enterText(find.byType(TextField), 'zzz');
    await settle(tester, 2);
    expect(find.text('找不到「zzz」'), findsOneWidget);
  });

  testWidgets('木頭書櫃：每年一層、年份不記得一層、書脊、借閱卡、借出', (tester) async {
    final store = await seed(tester);
    await open(tester, store, tab: BookshelfTab.shelf);
    expect(find.text('${now.year} 讀完  3 本'), findsOneWidget);
    expect(find.text('${now.year - 1} 讀完  1 本'), findsOneWidget);
    expect(find.text('2019 讀完  1 本'), findsOneWidget);
    expect(find.text('年份不記得  1 本'), findsOneWidget);
    expect(find.text('2019'), findsWidgets); // 緞帶
    await tapText(tester, '書脊朝外');
    expect(find.text('62%'), findsOneWidget);
    await tester.tap(find.text('原子習慣').first);
    await settle(tester, 4);
    expect(find.text('改書名／作者'), findsOneWidget);
    await tapText(tester, '完成');
    await tapText(tester, '借閱卡');
    expect(find.text('讀 書 卡'), findsOneWidget);
    expect(find.text('讀中'), findsNWidgets(3));
    await tapText(tester, '解憂雜貨店');
    expect(find.text('改書名／作者'), findsOneWidget);
    await tapText(tester, '完成');
    await tester.tap(find.widgetWithText(FilledButton, '借出').first);
    await settle(tester, 4);
    expect(
      (await books(tester, store)).firstWhere((b) => b.id == 'w1').status,
      BookStatus.reading,
    );
    await tapText(tester, '大亨小傳');
    await tapText(tester, '完成');
    await tapText(tester, '封面朝外');
    // 今年那層的「＋」：加一本已讀。
    await tester.tap(find.byIcon(Icons.add_rounded).at(3));
    await settle(tester, 4);
    expect(find.text('新增一本書'), findsOneWidget);
  });

  testWidgets('時間軸：條、日期不完整、日誌、換年、月曆、想讀開始讀', (tester) async {
    final store = await seed(tester);
    await open(tester, store, tab: BookshelfTab.timeline);
    expect(find.textContaining('日期不完整・畫不成條'), findsOneWidget);
    expect(find.textContaining('想起來可以點開補'), findsNWidgets(4));
    expect(find.textContaining('開始讀', findRichText: true), findsWidgets);
    await tester.tap(find.byTooltip('上一個').first);
    await settle(tester, 3);
    expect(find.text('${now.year - 1} 年'), findsOneWidget);
    await tester.tap(find.byTooltip('下一個').first);
    await settle(tester, 3);
    await tester.tap(find.text('沙丘').first);
    await settle(tester, 4);
    await tapText(tester, '完成');
    await tapText(tester, '月曆');
    expect(find.textContaining('${now.year} 年 ${now.month} 月'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('上一個').first);
      await settle(tester, 2);
    }
    await tester.tap(find.byTooltip('下一個').first);
    await settle(tester, 2);
    await tapText(tester, '想讀');
    expect(find.text('1'), findsOneWidget);
    await tapText(tester, '開始讀');
    expect(
      (await books(tester, store)).firstWhere((b) => b.id == 'w1').start,
      today,
    );
    await tapText(tester, '精實創業');
    await tapText(tester, '完成');
    await tapText(tester, '加一本想讀');
    expect(find.text('新增一本書'), findsOneWidget);
  });

  testWidgets('年度回顧：本數、月份不記得、年份不記得、最快最久最喜歡、去年、想讀開始讀', (tester) async {
    final store = await seed(tester);
    await open(tester, store, tab: BookshelfTab.review);
    expect(find.text('3'), findsWidgets);
    expect(find.text('月份不記得・1 本'), findsOneWidget);
    expect(find.text('另有 1 本不記得哪一年讀完：'), findsOneWidget);
    expect(find.text('⚡ 最快讀完'), findsOneWidget);
    expect(find.text('🐢 讀最久'), findsOneWidget);
    expect(find.text('❤️ 最喜歡'), findsOneWidget);
    expect(find.textContaining('1 本日期不完整沒算進平均'), findsOneWidget);
    await tapText(tester, '小王子');
    await tapText(tester, '完成');
    await tapText(tester, '開始讀');
    expect(
      (await books(tester, store)).firstWhere((b) => b.id == 'w1').status,
      BookStatus.reading,
    );
    await tester.tap(find.byTooltip('上一個').first);
    await settle(tester, 3);
    expect(find.text('${now.year - 1} 年的閱讀'), findsOneWidget);
    expect(find.textContaining('平均一本 17 天'), findsOneWidget);
    await tester.tap(find.byTooltip('上一個').first);
    await settle(tester, 3);
    expect(find.textContaining('一樣多'), findsOneWidget);
    await tester.tap(find.byTooltip('下一個').first);
    await settle(tester, 3);
    await tester.tap(find.byTooltip('下一個').first);
    await settle(tester, 3);
    // 2019 年：只有一本，月份不記得、平均算不出來。
    for (var i = 0; i < now.year - 2019; i++) {
      await tester.tap(find.byTooltip('上一個').first);
      await settle(tester, 1);
    }
    expect(find.textContaining('平均天數算不出來'), findsOneWidget);
    await tester.tap(find.byTooltip('下一個').first);
    await settle(tester, 2);
    expect(find.textContaining('少了 1 本'), findsOneWidget);
  });

  testWidgets('封面流：滑動切換、讀完了打開詳情、想讀開始、書牆篩選', (tester) async {
    final store = await seed(tester);
    await open(tester, store, tab: BookshelfTab.flow);
    expect(find.textContaining('（1/3）'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('（2/3）'), findsOneWidget);
    // 點旁邊那本會滑過去；點中間那本開詳情。
    await tester.tap(find.byType(BookCover).first, warnIfMissed: false);
    await settle(tester, 6);
    await closeOverlays(tester);
    await tapText(tester, '更新進度');
    expect(find.text('改書名／作者'), findsOneWidget);
    await tapText(tester, '完成');
    await tapText(tester, '✓ 讀完了');
    expect(find.text('改書名／作者'), findsOneWidget); // 讀完了直接打開詳情
    await tapText(tester, '完成');
    expect(
      (await books(
        tester,
        store,
      )).where((b) => b.status == BookStatus.reading).length,
      2,
    );
    await tapText(tester, '▶ 開始');
    expect(
      (await books(
        tester,
        store,
      )).where((b) => b.status == BookStatus.reading).length,
      3,
    );
    await tapText(tester, '書牆 ›', i: 1);
    expect(find.textContaining('天 ★'), findsWidgets);
    for (final f in ['閱讀中', '想讀', '全部']) {
      await tester.tap(find.widgetWithText(ChoiceChip, f));
      await settle(tester, 2);
    }
    expect(find.textContaining('開始日不明'), findsOneWidget);
    await tester.tap(find.textContaining('讀到').first);
    await settle(tester, 4);
    await tapText(tester, '完成');
    await tapText(tester, '正在讀');
    await tapText(tester, '書牆 ›', i: 0);
    expect(find.textContaining('想讀・'), findsWidgets);
    await tapText(tester, '正在讀');
    await tester.drag(find.byType(ListView).last, const Offset(-600, 0));
    await settle(tester, 2);
  });

  testWidgets('詳情：狀態、日期三種寫法、評分、進度、心得、封面、書名、移除', (tester) async {
    final store = await seed(tester);
    await open(tester, store);
    Future<Book> get(String id) async =>
        (await books(tester, store)).firstWhere((x) => x.id == id);

    // 想讀 → 今天開始讀
    await tapText(tester, '精實創業');
    expect(find.text('改書名／作者'), findsOneWidget);
    await tapText(tester, '今天開始讀');
    expect((await get('w2')).start, today);
    expect(find.text('已經讀了 1 天'), findsOneWidget);
    // 進度
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    await settle(tester, 3);
    expect((await get('w2')).progress, greaterThan(0));
    // 開始日改成「不記得」→ 不算天數
    await tester.tap(find.widgetWithText(ChoiceChip, '不記得').first);
    await settle(tester, 3);
    expect((await get('w2')).start, '?');
    expect(find.textContaining('日期不完整，不算天數'), findsOneWidget);
    // 讀完了
    await tapText(tester, '讀完了（記今天 ${now.month}/${now.day}）');
    expect((await get('w2')).end, today);
    expect(find.textContaining('讀完的本數照算（算在 ${now.year} 年）'), findsOneWidget);
    // 開始改大概年份 → 選 2020
    await tester.tap(find.widgetWithText(ChoiceChip, '大概年份').first);
    await settle(tester, 3);
    expect((await get('w2')).start, '${now.year}');
    await tester.tap(find.byType(DropdownButton<int>).first);
    await settle(tester, 3);
    await tester.tap(find.text('約 ${now.year - 1} 年').last);
    await settle(tester, 3);
    expect((await get('w2')).start, '${now.year - 1}');
    // 開始改回日期（年份不是今年＝那年 1/1）
    await tester.tap(find.widgetWithText(ChoiceChip, '日期').first);
    await settle(tester, 3);
    expect((await get('w2')).start, '${now.year - 1}-01-01');
    expect(find.textContaining('平均一天'), findsOneWidget);
    // 用日期選擇器挑讀完日：直接按確定。
    await tester.tap(find.text('${now.month}/${now.day}').first);
    await settle(tester, 3);
    await tester.tap(find.text('OK').last);
    await settle(tester, 3);
    // 讀完改「不記得」再改回日期（沒年份＝今天）
    await tester.tap(find.widgetWithText(ChoiceChip, '不記得').last);
    await settle(tester, 3);
    expect((await get('w2')).end, '?');
    await tester.tap(find.widgetWithText(ChoiceChip, '日期').last);
    await settle(tester, 3);
    expect((await get('w2')).end, today);
    // 點同一種寫法不會變
    await tester.tap(find.widgetWithText(ChoiceChip, '日期').last);
    await settle(tester, 2);
    // 評分：點第 4 顆，再點一次取消
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.byIcon(Icons.star_outline_rounded)).at(3));
    await settle(tester, 3);
    expect((await get('w2')).rating, 4);
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.byIcon(Icons.star_rounded)).at(3));
    await settle(tester, 3);
    expect((await get('w2')).rating, 0);
    // 心得：打字停一下就存
    await tester.enterText(find.widgetWithText(TextField, '心得・摘句'), '好看');
    await tester.pump(const Duration(milliseconds: 700));
    await settle(tester, 3);
    expect((await get('w2')).note, '好看');
    await tester.enterText(find.widgetWithText(TextField, '心得・摘句'), '  ');
    // 封面：不是圖片 → 提示；是圖片 → 存起來；拿掉
    pickQueue.add(Uint8List.fromList([1, 2, 3]));
    await tapText(tester, '換封面（拍照或選圖片）');
    expect((await get('w2')).coverBase64, isNull);
    pickQueue.add(png());
    await tapText(tester, '換封面（拍照或選圖片）');
    expect((await get('w2')).coverBase64, isNotNull);
    await tapText(tester, '拿掉自己的封面');
    expect((await get('w2')).coverBase64, isNull);
    await tapText(tester, '換封面（拍照或選圖片）'); // 取消挑圖
    // 改書名：空白不存、有字存
    await tapText(tester, '改書名／作者');
    await tester.enterText(find.widgetWithText(TextField, '書名'), ' ');
    await tapText(tester, '儲存');
    expect(find.text('書名／作者'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '書名'), '精實創業（新版）');
    await tester.enterText(find.widgetWithText(TextField, '頁數（可不填）'), '400');
    await tapText(tester, '儲存');
    expect((await get('w2')).title, '精實創業（新版）');
    expect((await get('w2')).pages, 400);
    await tapText(tester, '改書名／作者');
    await tapText(tester, '取消');
    // 切回想讀：日期清掉；關掉時心得還沒存的會存
    await tester.tap(find.text('想讀').last);
    await settle(tester, 3);
    expect(((await get('w2')).start, (await get('w2')).end), (null, null));
    await tester.enterText(find.widgetWithText(TextField, '心得・摘句'), '關掉前打的');
    await tapText(tester, '完成');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect((await get('w2')).note, '關掉前打的');
    // 有搜尋封面的書：自己的封面拿掉叫「改回搜尋到的封面」；移除（取消、確定）
    await tapText(tester, '原子習慣');
    expect(find.textContaining('共 11 天'), findsOneWidget);
    pickQueue.add(png());
    await tapText(tester, '換封面（拍照或選圖片）');
    expect(find.text('改回搜尋到的封面'), findsOneWidget);
    await tapText(tester, '移除');
    await tapText(tester, '取消');
    await tapText(tester, '移除');
    await tester.tap(find.text('移除').last);
    await settle(tester, 4);
    expect((await books(tester, store)).any((x) => x.id == 'd1'), isFalse);
  });

  testWidgets('新增：搜尋帶封面、切狀態填日期、拍封面、手動、找不到、搜尋失敗', (tester) async {
    final store = await seed(tester);
    await open(tester, store);
    await tester.tap(find.byTooltip('新增一本書'));
    await settle(tester, 4);
    // 空白按搜尋不做事
    await tester.tap(find.byTooltip('搜尋'));
    await settle(tester, 2);
    expect(search.asked, isEmpty);
    await tester.enterText(find.byType(TextField).last, '沒有');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester, 3);
    expect(find.text('找不到「沒有」'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '錯');
    await tester.tap(find.byTooltip('搜尋'));
    await settle(tester, 3);
    expect(find.text('搜尋失敗（500）'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '迷宮');
    await tester.tap(find.byTooltip('搜尋'));
    await settle(tester, 3);
    expect(find.text('375 頁'), findsNothing);
    expect(find.text('James Dashner・375 頁'), findsOneWidget);
    await tapText(tester, '移動迷宮');
    expect(find.text('加入書櫃'), findsOneWidget);
    // 重選再選
    await tapText(tester, '‹ 重選');
    await tapText(tester, '移動迷宮');
    // 已讀：開始改不記得、讀完改大概年份
    await tester.tap(find.text('已讀').last);
    await settle(tester, 3);
    await tester.tap(find.widgetWithText(ChoiceChip, '不記得').first);
    await settle(tester, 2);
    await tester.tap(find.widgetWithText(ChoiceChip, '大概年份').last);
    await settle(tester, 2);
    expect(find.textContaining('以前讀的記不得日期'), findsOneWidget);
    // 拍封面：不是圖片、是圖片
    pickQueue.add(Uint8List.fromList([9]));
    await tapText(tester, '拍封面／選圖片');
    pickQueue.add(png());
    await tapText(tester, '拍封面／選圖片');
    expect(find.text('換一張'), findsOneWidget);
    await tapText(tester, '換一張'); // 取消
    await tapText(tester, '加入「已讀」');
    await tester.pump(const Duration(seconds: 4)); // 等「不是圖片」的提示消失
    await settle(tester, 2);
    final got = (await books(
      tester,
      store,
    )).firstWhere((b) => b.title == '移動迷宮');
    expect(
      (got.status, got.start, got.end, got.pages),
      (BookStatus.done, '?', '${now.year}', 375),
    );
    expect(got.coverBase64, isNotNull);
    expect(got.coverUrl, 'https://x/c.jpg');

    // 手動新增，切閱讀中，再切想讀；書名清空不能加
    await tester.tap(find.byTooltip('新增一本書'));
    await settle(tester, 4);
    await tester.enterText(find.byType(TextField).last, '我自己的書');
    await settle(tester, 2);
    await tapText(tester, '手動新增「我自己的書」');
    await tester.tap(find.text('閱讀中').last);
    await settle(tester, 2);
    await tester.tap(find.widgetWithText(ChoiceChip, '大概年份').first);
    await settle(tester, 2);
    await tester.tap(find.text('想讀').last);
    await settle(tester, 2);
    await tester.enterText(find.widgetWithText(TextField, '作者'), '我');
    await tester.enterText(find.widgetWithText(TextField, '書名'), ' ');
    await settle(tester, 2);
    await tapText(tester, '加入');
    expect(find.text('加入書櫃'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '書名'), '我自己的書');
    await tapText(tester, '加入「想讀」');
    await tester.pump(const Duration(seconds: 4)); // 等「書名不能空白」的提示消失
    await settle(tester, 2);
    final mine = (await books(
      tester,
      store,
    )).firstWhere((b) => b.title == '我自己的書');
    expect(
      (mine.status, mine.start, mine.author),
      (BookStatus.want, null, '我'),
    );

    // 搜尋結果沒作者也能加（閱讀中）
    await tester.tap(find.byTooltip('新增一本書'));
    await settle(tester, 4);
    await tester.enterText(find.byType(TextField).last, '勇氣');
    await tester.tap(find.byTooltip('搜尋'));
    await settle(tester, 3);
    await tapText(tester, '被討厭的勇氣');
    await tester.tap(find.text('閱讀中').last);
    await settle(tester, 2);
    await tapText(tester, '加入「閱讀中」');
    final r = (await books(
      tester,
      store,
    )).firstWhere((b) => b.title == '被討厭的勇氣');
    expect((r.status, r.start), (BookStatus.reading, today));
  });

  testWidgets('新增：連不上搜尋', (tester) async {
    await open(tester, MemoryStore(), failSearch: true);
    await tester.tap(find.byTooltip('新增一本書'));
    await settle(tester, 4);
    await tester.enterText(find.byType(TextField).last, '任何書');
    await tester.tap(find.byTooltip('搜尋'));
    await settle(tester, 3);
    expect(find.text('連不上搜尋，可以直接手動新增'), findsOneWidget);
    expect(find.text('手動新增「任何書」'), findsOneWidget);
  });

  testWidgets('同步下載新資料（dataRevision 變了）會重讀', (tester) async {
    final store = MemoryStore();
    await open(tester, store);
    await tester.runAsync(
      () => BookRepository(
        store,
      ).save(Book(id: 'n', title: '雲端來的', addedAt: DateTime(2026))),
    );
    final ctx = tester.element(find.byType(BookshelfPage));
    final container = ProviderScope.containerOf(ctx);
    container.read(dataRevisionProvider.notifier).state++;
    await settle(tester, 4);
    expect(find.text('雲端來的'), findsWidgets);
  });

  testWidgets('每個分頁每個按鈕都點一次不會壞', (tester) async {
    final store = await seed(tester);
    for (final t in BookshelfTab.values) {
      final router = await pumpPage(
        tester,
        store,
        () => BookshelfPage(initialTab: t),
        size: size,
        overrides: [
          bookSearchServiceProvider.overrideWithValue(_FakeSearch()),
          bookCoverPickerProvider.overrideWithValue(() async => null),
        ],
      );
      await settle(tester, 4);
      expect(await pokeAll(tester, router, max: 120), greaterThan(5));
    }
  });
}
