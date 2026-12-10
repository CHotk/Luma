import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'app_bottom_nav.dart';
import 'package:go_router/go_router.dart';
import '../features/crypto_watch/crypto_watch_page.dart';
import '../features/jp_home/jp_log_page.dart';
import '../features/music/music_pages.dart';
import '../features/crypto_watch/trade_day_page.dart';
import '../features/crypto_watch/trade_journal_page.dart';
import '../features/crypto_watch/trade_report_page.dart';
import '../features/smoking_log/smoking_page.dart';
import '../features/smoking_log/smoking_stats_page.dart';
import '../features/bookshelf/bookshelf_page.dart';
import '../features/job_radar/job_radar_page.dart';
import '../features/drinking_log/drinking_page.dart';
import '../shared/web/web_redirect.dart';
import '../features/drinking_log/drinking_stats_page.dart';
import '../features/app_home/app_home_page.dart';

import '../features/debt/debt_calendar_page.dart';
import '../features/debt/debt_lock.dart';
import '../features/debt/debt_page.dart';
import '../features/diary/diary_page.dart';
import '../features/fitness/fitness_home_page.dart';
import '../features/fitness/fitness_stats_page.dart';
import '../features/history/history_page.dart';
import '../features/history/round_detail_page.dart';
import '../features/home/home_page.dart';
import '../features/jp_home/jp_home_page.dart';
import '../features/i88/i88_log_page.dart';
import '../features/i88/i88_page.dart';
import '../features/ledger/ledger_log_page.dart';
import '../features/ledger/ledger_page.dart';
import '../features/ledger/ledger_subs_page.dart';
import '../features/jp_home/jp_stats_page.dart';
import '../features/jp_light/jp_light_page.dart';
import '../features/kana_exam/kana_exam_light_select_page.dart';
import '../features/kana_exam/kana_exam_history_page.dart';
import '../features/local_storage/local_storage_page.dart';
import '../features/kana_exam/kana_exam_mode_select_page.dart';
import '../features/kana_exam/kana_exam_page.dart';
import '../features/kana_exam/kana_exam_row_select_page.dart';
import '../features/kana_practice/kana_practice_history_page.dart';
import '../features/kana_practice/kana_practice_page.dart';
import '../features/library/library_page.dart';
import '../features/mastered/mastered_page.dart';
import '../domain/models/note_collection.dart';
import '../features/notes/note_detail_page.dart';
import '../features/notes/notes_page.dart';
import '../features/word_detail/word_detail_page.dart';
import '../features/quiz/quiz_page.dart';
import '../features/result/result_page.dart';
import '../features/settings/debug_log_page.dart';
import '../features/settings/home_card_order_page.dart';
import '../features/settings/all_settings_page.dart';
import '../features/splash/splash_page.dart';
import '../features/sync/sync_log_page.dart';
import '../features/sync/sync_page.dart';
import '../features/yt_tracker/yt_category_order_page.dart';
import '../features/yt_tracker/yt_playlists_page.dart';
import '../features/yt_tracker/yt_tracker_browse_page.dart';
import '../features/yt_tracker/yt_tracker_channel_page.dart';
import '../features/yt_tracker/yt_tracker_home_page.dart';
import '../features/yt_tracker/yt_channel_log_page.dart';
import '../features/yt_tracker/yt_purged_channels_page.dart';
import '../features/yt_tracker/yt_trash_page.dart';

/// 最外層 Navigator 的 key。給「發起的頁面已經被關掉，事情做完還是要
/// 跳提示」的情況拿 context 用（例如同步途中離開設定頁，見
/// `r2_sync_section.dart`）。
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// 畫面最上面那一頁的路徑。不能用 `currentConfiguration.uri`：用 push 開的
/// 頁面（設定、頻道頁、練習…）那個 uri 還是底下那頁的，底部分頁列就會以為
/// 還在 YT／首頁，蓋到設定頁上（2026-10-14 使用者回報設定頁捲到底被擋住）。
String currentAppPath() {
  final cfg = appRouter.routerDelegate.currentConfiguration;
  if (cfg.isEmpty) return cfg.uri.path;
  return Uri.parse(cfg.last.matchedLocation).path;
}

/// 換頁通知：畫面要跟著路徑變的（底部分頁列、同步進度條）聽這個，不要直接聽
/// `appRouter.routerDelegate`——go_router 第一次開 App 時是在畫面建到一半的時候
/// 通知換頁的，直接重畫會噴「build 期間 setState」（2026-11-13 路由測試抓到），
/// 這種時候延到這一格畫完再通知。
final Listenable appRouteChanges = _RouteChanges();

class _RouteChanges extends ChangeNotifier {
  _RouteChanges() {
    appRouter.routerDelegate.addListener(_onRoute);
  }

  void _onRoute() {
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }
}

/// 全 App 的路徑只在這裡定義，畫面裡不准自己組路徑字串。

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  // 底部分頁列要知道有沒有對話框／底部面板開著（見 app_bottom_nav.dart）。
  observers: [navBarRouteObserver],
  routes: [
    GoRoute(path: '/', builder: (_, _) => const SplashPage()),
    // 看盤／抽菸／喝酒各自獨立的頁面（不共用）。
    GoRoute(path: '/crypto-watch', builder: (_, _) => const CryptoWatchPage()),
    GoRoute(
      path: '/crypto-watch/journal',
      builder: (_, _) => const TradeJournalPage(),
    ),
    GoRoute(
      path: '/crypto-watch/report',
      builder: (_, state) => TradeReportPage(
        initialMonth: _parseMonth(state.uri.queryParameters['m']),
      ),
    ),
    GoRoute(
      path: '/crypto-watch/day/:d',
      builder: (_, state) => TradeDayPage(
        day: _parseDay(state.pathParameters['d']) ?? DateTime.now(),
      ),
    ),
    // 負債每月還款表（2026-10-08）：主畫面是設計稿版本 1，月曆是版本 2。
    // 兩頁都要先過密碼鎖（跟日記同一組密碼，見 DebtLockGate）。
    GoRoute(
      path: '/debt',
      builder: (_, _) => const DebtLockGate(title: '負債管理', child: DebtPage()),
    ),
    GoRoute(
      path: '/debt/calendar',
      builder: (_, _) =>
          const DebtLockGate(title: '還款月曆', child: DebtCalendarPage()),
    ),
    // 記帳（2026-11-03，設計稿版本 1）：四個分頁各一個網址，下方膠囊分頁
    // 列見 app_bottom_nav.dart。舊的 /tally 是給朋友的 cen_tally，不一樣。
    for (final t in LedgerTab.values)
      GoRoute(
        path: t.path,
        builder: (_, _) => LedgerPage(tab: t),
      ),
    // 記帳操作紀錄（2026-11-03）：只增不刪的 log，從設定的「記帳」分頁進來。
    GoRoute(path: '/ledger/log', builder: (_, _) => const LedgerLogPage()),
    GoRoute(path: '/ledger/subs', builder: (_, _) => const LedgerSubsPage()),
    // i88（2026-11-03）：單純記輸贏、月曆卡看每月達標，跟交易分開。
    GoRoute(path: '/i88', builder: (_, _) => const I88Page()),
    GoRoute(path: '/i88/log', builder: (_, _) => const I88LogPage()),
    GoRoute(path: '/smoking-log', builder: (_, _) => const SmokingPage()),
    GoRoute(
      path: '/smoking-log/stats',
      builder: (_, _) => const SmokingStatsPage(),
    ),
    GoRoute(path: '/drinking-log', builder: (_, _) => const DrinkingPage()),
    // 書櫃（2026-12-08）：五個分頁共用一份書單。
    GoRoute(path: '/bookshelf', builder: (_, _) => const BookshelfPage()),
    // 接案雷達（2026-12-10）：Threads 搜關鍵字，新的推 Telegram。
    GoRoute(path: '/job-radar', builder: (_, _) => const JobRadarPage()),
    GoRoute(
      path: '/drinking-log/stats',
      builder: (_, _) => const DrinkingStatsPage(),
    ),
    // 記帳 2026-10-20 搬出去成獨立 App（cen_tally）。舊網址（給朋友的
    // #/tally-solo 等）直接轉過去，連結不會壞。
    for (final p in ['/tally', '/tally/log', '/tally-solo'])
      GoRoute(
        path: p,
        redirect: (_, _) {
          redirectTo(
            'https://chotk.github.io/cen_tally/${p == '/tally/log' ? '#/log' : ''}',
          );
          return '/start';
        },
      ),
    GoRoute(path: '/start', builder: (_, _) => const AppHomePage()),
    // 音樂功能（2026-10-19）：首頁／搜尋／音樂庫三格，歌手、歌曲、歌單疊上去。
    GoRoute(path: '/music', builder: (_, _) => const MusicHomePage()),
    GoRoute(path: '/music/search', builder: (_, _) => const MusicSearchPage()),
    GoRoute(path: '/music/log', builder: (_, _) => const MusicEventLogPage()),
    GoRoute(
      path: '/music/library',
      builder: (_, state) => MusicLibraryPage(
        initialTab: state.uri.queryParameters['tab'],
        initialGender: state.uri.queryParameters['g'],
      ),
    ),
    GoRoute(
      path: '/music/artist/:id',
      builder: (_, state) =>
          MusicArtistPage(artistId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/music/work/:id',
      builder: (_, state) => MusicWorkPage(workId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/music/list/:id',
      builder: (_, state) =>
          MusicPlaylistPage(playlistId: state.pathParameters['id']!),
    ),
    GoRoute(path: '/home', builder: (_, _) => const HomePage()),
    GoRoute(path: '/jp-home', builder: (_, _) => const JpHomePage()),
    GoRoute(path: '/jp-stats', builder: (_, _) => const JpStatsPage()),
    // 日文練習紀錄（手寫＋考試＋點亮）；extra 是 'light' 就只看點亮。
    GoRoute(
      path: '/jp-log',
      builder: (_, state) => JpLogPage(lightOnly: state.extra == 'light'),
    ),
    GoRoute(
      path: '/jp-light',
      // extra 是剛點亮的那一行（考試全對按「看櫻花樹」帶過來），進來跳慶祝。
      builder: (_, state) => JpLightPage(celebrateRow: state.extra as String?),
    ),
    GoRoute(path: '/quiz', builder: (_, _) => const QuizPage()),
    GoRoute(path: '/result', builder: (_, _) => const ResultPage()),
    GoRoute(path: '/history', builder: (_, _) => const HistoryPage()),
    GoRoute(
      path: '/round/:at',
      // 一輪已經沒有編號了，路由參數是那一輪共用的 at 時戳（ISO8601，
      // 用 Uri.encodeComponent 編碼過，因為冒號跟點在路徑片段裡不安全）
      // ——見 history_repository.dart／history_page.dart 的說明。
      builder: (_, state) =>
          RoundDetailPage(at: _parseRoundAt(state.pathParameters['at'])),
    ),
    GoRoute(path: '/library', builder: (_, _) => const LibraryPage()),
    GoRoute(
      path: '/kana-practice',
      // extra 是日文首頁預覽卡片點空白處帶進來的起始選擇（見
      // jp_home_page.dart 的說明），沒有就是一般從按鈕進來，從第一行
      // 開始選。
      builder: (_, state) =>
          KanaPracticePage(initial: state.extra as KanaPracticeInitial?),
    ),
    GoRoute(
      path: '/kana-practice/history',
      builder: (_, _) => const KanaPracticeHistoryPage(),
    ),
    GoRoute(
      path: '/kana-exam',
      builder: (_, _) => const KanaExamModeSelectPage(),
      routes: [
        GoRoute(path: 'rows', builder: (_, _) => const KanaExamRowSelectPage()),
        GoRoute(
          path: 'light',
          builder: (_, _) => const KanaExamLightSelectPage(),
        ),
        GoRoute(
          path: 'history',
          builder: (_, _) => const KanaExamHistoryPage(),
        ),
        GoRoute(
          path: 'start',
          // extra 是進來的方式決定的型別：詞彙模式從模式選擇頁直接帶
          // `ExamMode.vocab` 進來（不用選範圍）；50 音模式從選題範圍頁
          // 帶 `(ExamMode.kana, Set<String>)` 進來（選中的行）。兩種都
          // 沒對到就沒得考，直接退回選擇頁（正常操作不會發生，防的是
          // 有人直接打網址）。
          builder: (_, state) {
            final extra = state.extra;
            if (extra is ExamMode) {
              return KanaExamPage(mode: extra);
            }
            // 點亮模式：帶的是那一行（あ、か…）。
            if (extra is String) {
              return KanaExamPage(mode: ExamMode.kana, lightRow: extra);
            }
            if (extra is (ExamMode, Set<String>)) {
              return KanaExamPage(mode: extra.$1, selectedRows: extra.$2);
            }
            return const KanaExamModeSelectPage();
          },
        ),
      ],
    ),
    GoRoute(path: '/diary', builder: (_, _) => const DiaryPage()),
    GoRoute(path: '/yt-tracker', builder: (_, _) => const YtTrackerHomePage()),
    GoRoute(
      path: '/yt-tracker/browse',
      // extra 是從首頁點哪個分類資料夾進來的（見 yt_tracker_home_page.dart），
      // 沒帶（例如有人直接打網址）就當作沒篩選，顯示全部。
      builder: (_, state) => YtTrackerBrowsePage(
        initialCategoryIds: state.extra as Set<String>? ?? const {},
      ),
    ),
    GoRoute(
      path: '/yt-tracker/channel/:id',
      builder: (_, state) =>
          YtTrackerChannelPage(channelId: state.pathParameters['id'] ?? ''),
    ),
    GoRoute(path: '/yt-tracker/trash', builder: (_, _) => const YtTrashPage()),
    // 播放清單（2026-10-14，設計稿第 1 版）。
    GoRoute(path: '/yt-playlists', builder: (_, _) => const YtPlaylistsPage()),
    GoRoute(
      path: '/yt-playlists/:id',
      builder: (_, state) =>
          YtPlaylistPage(playlistId: state.pathParameters['id'] ?? ''),
    ),
    GoRoute(
      path: '/yt-tracker/channel/:id/log',
      builder: (_, state) =>
          YtChannelLogPage(channelId: state.pathParameters['id']!),
    ),
    // 全部頻道的紀錄（2026-10-06）。從分類頁進來帶那幾個分類的 id。
    GoRoute(
      path: '/yt-tracker/log',
      builder: (_, state) => YtChannelLogPage(
        categoryIds: (state.extra as Set<String>?) ?? const {},
      ),
    ),
    GoRoute(
      path: '/yt-tracker/purged',
      builder: (_, _) => const YtPurgedChannelsPage(),
    ),
    GoRoute(
      path: '/yt-tracker/trash/browse',
      // 垃圾桶點進分類：跟一般分類頁同一頁，開垃圾桶模式（2026-10-06）。
      builder: (_, state) => YtTrackerBrowsePage(
        initialCategoryIds: state.extra as Set<String>,
        trash: true,
      ),
    ),
    GoRoute(
      path: '/yt-tracker/category-order',
      builder: (_, _) => const YtCategoryOrderPage(),
    ),
    GoRoute(path: '/fitness', builder: (_, _) => const FitnessHomePage()),
    GoRoute(
      path: '/fitness/stats',
      builder: (_, _) => const FitnessStatsPage(),
    ),
    GoRoute(path: '/mastered', builder: (_, _) => const MasteredPage()),
    GoRoute(path: '/notes', builder: (_, _) => const NotesPage()),
    // 全部功能的設定在同一頁（2026-10-15）：帶著點齒輪那頁的路徑，先跳到那段。
    GoRoute(
      path: '/settings',
      builder: (_, state) =>
          AllSettingsPage(fromLocation: state.extra as String?),
    ),
    // 舊路徑，留著當別名。
    GoRoute(
      path: '/settings/other',
      builder: (_, state) =>
          AllSettingsPage(fromLocation: state.extra as String?),
    ),
    // 英文／日文首頁卡片順序（2026-10-05 使用者要求）。
    GoRoute(
      path: '/home-card-order/:track',
      builder: (_, state) {
        // App 首頁圖示格的功能順序也走同一頁（2026-10-06）。
        return switch (state.pathParameters['track']) {
          'app' => const HomeCardOrderPage(
            track: 'app',
            title: '首頁功能順序',
            cards: appHomeCards,
          ),
          'jp' => const HomeCardOrderPage(
            track: 'jp',
            title: '日文首頁卡片順序',
            cards: jpHomeCards,
          ),
          _ => const HomeCardOrderPage(
            track: 'en',
            title: '英文首頁卡片順序',
            cards: enHomeCards,
          ),
        };
      },
    ),
    GoRoute(path: '/debug-log', builder: (_, _) => const DebugLogPage()),
    GoRoute(
      path: '/local-storage',
      builder: (_, _) => const LocalStoragePage(),
    ),
    GoRoute(path: '/sync', builder: (_, _) => const SyncPage()),
    GoRoute(path: '/sync/log', builder: (_, _) => const SyncLogPage()),
    GoRoute(
      path: '/notes/:collection/:no',
      builder: (_, state) => NoteDetailPage(
        collection: NoteCollection.parse(state.pathParameters['collection']),
        no: state.pathParameters['no'] ?? '',
      ),
    ),
    GoRoute(
      path: '/word/:word',
      builder: (_, state) =>
          WordDetailPage(word: state.pathParameters['word'] ?? ''),
    ),
  ],
);

/// 交易&自律的網址參數：月份 `2026-9`、日期 `2026-9-5`，格式不對回傳 null。
DateTime? _parseMonth(String? s) {
  final p = s?.split('-').map(int.tryParse).toList();
  if (p == null || p.length != 2 || p.contains(null)) return null;
  return DateTime(p[0]!, p[1]!);
}

/// 一輪的時間（編碼過的 ISO8601）。亂打的網址解不開、讀不懂就當 DateTime(0)，
/// 不要整頁噴錯（2026-11-13 路由測試抓到 `/round/壞掉` 直接丟例外）。
DateTime _parseRoundAt(String? raw) {
  var s = raw ?? '';
  try {
    s = Uri.decodeComponent(s);
  } on ArgumentError {
    // 已經是解開的、或 % 後面不是編碼，就用原本的字。
  }
  return DateTime.tryParse(s) ?? DateTime(0);
}

DateTime? _parseDay(String? s) {
  final p = s?.split('-').map(int.tryParse).toList();
  if (p == null || p.length != 3 || p.contains(null)) return null;
  return DateTime(p[0]!, p[1]!, p[2]!);
}
