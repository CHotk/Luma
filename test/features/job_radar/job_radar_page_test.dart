import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lume/app/providers.dart';
import 'package:lume/data/repositories/job_radar_repository.dart';
import 'package:lume/data/services/job_radar_service.dart';
import 'package:lume/domain/models/job_radar.dart';
import 'package:lume/features/job_radar/job_radar_page.dart';

import '../../support/poke.dart';

class _Api extends JobRadarService {
  List<String> ids = const ['1'];
  bool searchFails = false;
  String? chatId;
  bool tgFails = false;
  bool publishFails = false;
  final published = <String>[];
  final sent = <String>[];

  @override
  Future<List<JobHit>> searchThreads(
    String token,
    String keyword, {
    DateTime? now,
  }) async {
    if (searchFails) throw JobRadarException('Threads 搜尋失敗（400）');
    return [
      for (final id in ids)
        JobHit(
          id: id,
          keyword: keyword,
          text: id == 'empty' ? '' : '徵 Flutter 接案 $id',
          username: 'boss$id',
          permalink: id == 'nolink' ? '' : 'https://t/$id',
          postedAt: DateTime.now().subtract(const Duration(hours: 2)),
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
    if (tgFails) throw JobRadarException('Telegram 傳送失敗（401）');
    sent.add(text);
  }

  @override
  Future<String?> findTelegramChatId(String botToken) async => chatId;

  @override
  Future<String> publishThreads(String token, String text) async {
    if (publishFails) throw JobRadarException('Threads 發文失敗（400）');
    published.add(text);
    return 'P';
  }
}

/// 接案雷達頁（2026-12-10）：沒設定的提示、關鍵字增刪、一打開自動搜、
/// 新的／已留言／略過、金鑰設定（自動抓對話 id、測試訊息）、發文、390 寬不超出。
void main() {
  Future<(MemoryStore, _Api)> pump(
    WidgetTester tester, {
    bool creds = false,
    List<String> keywords = const [],
    DateTime? lastCheck,
    _Api? api,
    Size size = const Size(420, 1400),
  }) async {
    final store = MemoryStore();
    final a = api ?? _Api();
    await tester.runAsync(() async {
      final repo = JobRadarRepository(store);
      if (creds) {
        await repo.saveCredentials(
          threadsToken: 'TK',
          telegramToken: 'BT',
          telegramChatId: '42',
        );
      }
      for (final k in keywords) {
        await repo.addKeyword(k);
      }
      if (lastCheck != null) await repo.saveLastCheck(lastCheck);
    });
    await pumpPage(
      tester,
      store,
      () => const JobRadarPage(),
      overrides: [jobRadarServiceProvider.overrideWithValue(a)],
      size: size,
    );
    await settle(tester, 6);
    return (store, a);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final f = find.text(text).last;
    await tester.ensureVisible(f);
    await tester.tap(f);
    await settle(tester);
  }

  testWidgets('什麼都沒設定：提示卡、還沒搜過、按搜尋叫你先填 token', (tester) async {
    await pump(tester);
    expect(find.text('還沒設定好'), findsOneWidget);
    expect(find.textContaining('Threads token：'), findsOneWidget);
    expect(find.textContaining('Telegram 機器人：'), findsOneWidget);
    expect(find.text('還沒搜過'), findsOneWidget);
    expect(find.text('還沒找到貼文，按「立即搜尋」試試'), findsOneWidget);
    await tapText(tester, '立即搜尋');
    expect(find.text('先到設定填 Threads token'), findsOneWidget);
  });

  testWidgets('有 token 沒關鍵字：叫你先加；加、重複、刪', (tester) async {
    await pump(tester, creds: true);
    expect(find.text('還沒設定好'), findsNothing);
    await tapText(tester, '立即搜尋');
    expect(find.text('先加一個關鍵字'), findsOneWidget);

    await tapText(tester, '關鍵字');
    await tester.enterText(find.byType(TextField), '外包');
    await tapText(tester, '加入');
    expect(find.text('外包'), findsOneWidget);

    await tapText(tester, '關鍵字');
    await tester.enterText(find.byType(TextField), ' 外包 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.text('「外包」已經有了'), findsOneWidget);

    await tapText(tester, '關鍵字');
    await tapText(tester, '取消');
    await tester.tap(find.byTooltip('刪掉「外包」'));
    await settle(tester);
    expect(find.text('外包'), findsNothing);
  });

  testWidgets('一打開就自動搜：列出新的、推 Telegram、改狀態搬分頁', (tester) async {
    final api = _Api()..ids = ['1', 'empty', 'nolink'];
    await pump(tester, creds: true, keywords: ['Flutter'], api: api);
    expect(find.text('找到 3 篇新的'), findsOneWidget);
    expect(find.text('已推 3 則到 Telegram'), findsOneWidget);
    expect(api.sent, hasLength(3));
    expect(find.text('@boss1'), findsOneWidget);
    expect(find.text('2 小時前'), findsWidgets);
    expect(find.text('（沒有文字）'), findsOneWidget);
    expect(find.text('開啟去留言'), findsNWidgets(2)); // 沒連結的沒有這顆
    expect(find.text('上次搜尋：剛剛'), findsOneWidget);
    expect(find.text('新的 3'), findsOneWidget);

    await tester.tap(find.text('開啟去留言').first);
    await tester.tap(find.text('已留言').first);
    await settle(tester);
    await tester.tap(find.text('略過').first);
    await settle(tester);
    await tester.tap(find.text('略過').first);
    await settle(tester);
    expect(find.text('新的都處理完了'), findsOneWidget);

    await tester.tap(find.text('已留言 1'));
    await settle(tester);
    expect(find.text('@boss1'), findsOneWidget);
    await tapText(tester, '放回新的');
    expect(find.text('還沒有留言過的'), findsOneWidget);

    await tester.tap(find.text('略過 2'));
    await settle(tester);
    expect(find.text('放回新的'), findsNWidgets(2));
    await tapText(tester, '已留言');
    await tester.tap(find.text('略過 1'));
    await settle(tester);
    await tapText(tester, '放回新的');
    expect(find.text('沒有略過的'), findsOneWidget);
  });

  testWidgets('剛搜過不會一打開又搜；手動搜沒新的；搜失敗講原因', (tester) async {
    final api = _Api();
    await pump(
      tester,
      creds: true,
      keywords: ['外包'],
      lastCheck: DateTime.now().subtract(const Duration(minutes: 5)),
      api: api,
    );
    expect(find.text('上次搜尋：5 分鐘前'), findsOneWidget);
    expect(api.sent, isEmpty);
    api.ids = const [];
    await tapText(tester, '立即搜尋');
    expect(find.text('沒有新的貼文'), findsOneWidget);
    api.searchFails = true;
    await settle(tester, 10);
    await tapText(tester, '立即搜尋');
    expect(find.text('有些沒搜成功'), findsOneWidget);
  });

  testWidgets('金鑰設定：抓對話 id（沒 token／還沒傳話／抓到）、測試訊息、儲存', (tester) async {
    final api = _Api();
    final (store, _) = await pump(tester, api: api);
    await tester.tap(find.byTooltip('金鑰設定'));
    await settle(tester);
    expect(find.text('只存在這台裝置，不會同步到雲端。'), findsOneWidget);

    await tapText(tester, '自動抓');
    expect(find.text('先貼上機器人 token'), findsOneWidget);
    await tapText(tester, '傳一則測試訊息');
    expect(find.text('機器人 token 跟對話 id 都要有'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Threads access token'),
      'TK',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '機器人 token（@BotFather 給的）'),
      'BT',
    );
    await tapText(tester, '自動抓');
    expect(find.text('還找不到'), findsOneWidget);

    api.chatId = '777';
    await settle(tester, 10);
    await tapText(tester, '自動抓');
    expect(find.text('抓到了，已存好'), findsOneWidget);
    expect(store.data['job_radar.tg_chat'], '777');

    api.tgFails = true;
    await settle(tester, 10);
    await tapText(tester, '傳一則測試訊息');
    expect(find.text('Telegram 傳送失敗（401）'), findsOneWidget);
    api.tgFails = false;
    await settle(tester, 10);
    await tapText(tester, '傳一則測試訊息');
    expect(find.text('已傳出，去 Telegram 看看'), findsOneWidget);
    expect(api.sent, hasLength(1));

    await tapText(tester, '儲存');
    expect(store.data['job_radar.threads_token'], 'TK');
    expect(find.text('還沒設定好'), findsNothing);

    // 再打開：存過的值帶回來。
    await tester.pump(const Duration(seconds: 4)); // 等頂端提示收掉，不然擋住按鈕
    await settle(tester);
    await tester.tap(find.byTooltip('金鑰設定'));
    await settle(tester);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, '對話 id'))
          .controller!
          .text,
      '777',
    );
  });

  testWidgets('發文：空的不能按、沒 token、取消、成功、失敗', (tester) async {
    final api = _Api();
    final (store, _) = await pump(tester, api: api);
    await tester.tap(find.byTooltip('發一篇 Threads'));
    await settle(tester);
    final send = find
        .ancestor(
          of: find.text('發佈'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        )
        .first;
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '接案中');
    await settle(tester);
    await tester.tap(send);
    await settle(tester);
    expect(find.text('先到金鑰設定填 Threads token'), findsOneWidget);

    store.data['job_radar.threads_token'] = 'TK';
    await settle(tester, 10);
    await tester.tap(send);
    await settle(tester);
    expect(find.text('發佈到 Threads？'), findsOneWidget);
    await tapText(tester, '取消');
    expect(api.published, isEmpty);

    api.publishFails = true;
    await tester.tap(send);
    await settle(tester);
    await tapText(tester, '發佈');
    expect(find.text('Threads 發文失敗（400）'), findsOneWidget);

    api.publishFails = false;
    await settle(tester, 10);
    await tester.tap(send);
    await settle(tester);
    await tapText(tester, '發佈');
    expect(api.published, ['接案中']);
    expect(find.text('已發佈到 Threads'), findsOneWidget);
    expect(find.text('發一篇 Threads'), findsNothing);
  });

  testWidgets('390 寬：有貼文、沒設定，都不超出', (tester) async {
    final api = _Api()..ids = ['1'];
    await pump(tester, size: const Size(390, 1400));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      creds: true,
      keywords: ['很長很長的關鍵字一號', '很長很長的關鍵字二號', 'Flutter 外包'],
      api: api,
      size: const Size(390, 1400),
    );
    expect(find.text('@boss1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('幾分鐘前的說法', () {
    final now = DateTime(2026, 12, 10, 12);
    expect(jobRadarAgo(now, now), '剛剛');
    expect(jobRadarAgo(now.subtract(const Duration(minutes: 3)), now), '3 分鐘前');
    expect(jobRadarAgo(now.subtract(const Duration(hours: 5)), now), '5 小時前');
    expect(jobRadarAgo(now.subtract(const Duration(days: 2)), now), '2 天前');
    expect(jobRadarAgo(DateTime(2026, 1, 2), now), '2026/1/2');
  });
}
