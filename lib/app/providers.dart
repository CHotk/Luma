import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud/r2_client.dart';
import '../data/repositories/debt_repository.dart';
import '../data/repositories/i88_repository.dart';
import '../data/repositories/ledger_repository.dart';
import '../data/repositories/trade_repository.dart';
import '../data/repositories/smoking_repository.dart';
import '../data/repositories/book_repository.dart';
import '../data/repositories/drinking_repository.dart';
import '../data/services/book_search_service.dart';
import '../data/repositories/job_radar_repository.dart';
import '../data/services/job_radar_service.dart';
import '../data/repositories/diary_repository.dart';
import '../data/repositories/error_log_repository.dart';
import '../data/repositories/fitness_repository.dart';
import '../data/repositories/app_home_style_store.dart';
import '../data/repositories/history_repository.dart';
import '../data/repositories/home_card_order_store.dart';
import '../data/repositories/jp_home_ring_store.dart';
import '../data/repositories/jp_light_style_store.dart';
import '../data/repositories/yt_video_rating_store.dart';
import '../data/repositories/yt_video_song_store.dart';
import '../data/repositories/music_play_mode_store.dart';
import '../data/repositories/ledger_show_note_store.dart';
import '../data/repositories/ledger_sin_ask_store.dart';
import '../data/repositories/ledger_confirm_store.dart';
import '../data/repositories/ledger_usdt_rate_store.dart';
import '../data/repositories/ledger_row_title_store.dart';
import '../data/repositories/music_event_log_store.dart';
import '../data/repositories/music_play_log_store.dart';
import '../domain/models/music.dart';
import '../data/repositories/kana_exam_repository.dart';
import '../data/repositories/kana_practice_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/repositories/sync_log_repository.dart';
import '../data/repositories/word_repository.dart';
import '../data/repositories/yt_stats_refresh_setting_store.dart';
import '../data/repositories/yt_tracker_repository.dart';
import '../data/repositories/yt_embed_player_style_store.dart';
import '../data/repositories/nav_bar_prefs_store.dart';
import '../data/repositories/yt_display_prefs_store.dart';
import '../data/repositories/yt_playlist_store.dart';
import '../data/repositories/yt_video_open_mode_store.dart';
import '../data/repositories/usdt_twd_rate_store.dart';
import '../data/seed/app_defaults_loader.dart';
import '../data/seed/word_seed_loader.dart';
import '../data/storage/key_value_store.dart';
import '../domain/models/quiz.dart';
import '../domain/services/tts_service.dart';

/// 全 App 共用的東西只有這幾個：儲存、兩個 repository、時間來源。
/// 其餘狀態一律放各自 feature 的資料夾，不要往這裡塞。

/// 儲存後端。在 main() 用 overrideWithValue 注入，
/// 因為 SharedPreferences 要非同步開啟，不適合在 provider 裡等。
final keyValueStoreProvider = Provider<KeyValueStore>((ref) {
  throw UnimplementedError('請在 main() 用 overrideWithValue 注入');
});

/// 單字庫標籤下拉選單的排序偏好。跟 [keyValueStoreProvider] 同理，
/// 讀 `app_defaults.yaml` 需要非同步，不適合在 provider 裡等，
/// 在 main() 先讀好再用 overrideWithValue 注入。
final libraryTagOrderProvider = Provider<LibraryTagOrder>((ref) {
  throw UnimplementedError('請在 main() 用 overrideWithValue 注入');
});

final wordRepositoryProvider = Provider<WordRepository>(
  (ref) => WordRepository(
    store: ref.watch(keyValueStoreProvider),
    // 對錯次數是從紀錄加總出來的，所以單字庫依賴紀錄，不是反過來。
    history: ref.watch(historyRepositoryProvider),
  ),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(keyValueStoreProvider)),
);

final kanaPracticeRepositoryProvider = Provider<KanaPracticeRepository>(
  (ref) => KanaPracticeRepository(ref.watch(keyValueStoreProvider)),
);

final kanaExamRepositoryProvider = Provider<KanaExamRepository>(
  (ref) => KanaExamRepository(ref.watch(keyValueStoreProvider)),
);

final diaryRepositoryProvider = Provider<DiaryRepository>(
  (ref) => DiaryRepository(ref.watch(keyValueStoreProvider)),
);

final ytTrackerRepositoryProvider = Provider<YtTrackerRepository>(
  (ref) => YtTrackerRepository(ref.watch(keyValueStoreProvider)),
);

/// 交易&自律的每一單＋月初資金（2026-10-08）。看盤次數紀錄 2026-10-10
/// 使用者要求整個移除，不再讀寫。
final tradeRepositoryProvider = Provider<TradeRepository>(
  (ref) => TradeRepository(ref.watch(keyValueStoreProvider)),
);

/// 負債每月還款表（2026-10-08）：債務、繳款紀錄、月收入。
final debtRepositoryProvider = Provider<DebtRepository>(
  (ref) => DebtRepository(ref.watch(keyValueStoreProvider)),
);

/// i88（2026-11-03）：每筆輸贏、每月目標。
final i88RepositoryProvider = Provider<I88Repository>(
  (ref) => I88Repository(ref.watch(keyValueStoreProvider)),
);

/// 記帳（2026-11-03）：帳戶、交易、對帳點、預算。
final ledgerRepositoryProvider = Provider<LedgerRepository>(
  (ref) => LedgerRepository(ref.watch(keyValueStoreProvider)),
);

final smokingRepositoryProvider = Provider<SmokingRepository>(
  (ref) => SmokingRepository(ref.watch(keyValueStoreProvider)),
);

final drinkingRepositoryProvider = Provider<DrinkingRepository>(
  (ref) => DrinkingRepository(ref.watch(keyValueStoreProvider)),
);

/// 書櫃（2026-12-08）：五個分頁共用這一份書單。
final bookRepositoryProvider = Provider<BookRepository>(
  (ref) => BookRepository(ref.watch(keyValueStoreProvider)),
);

/// 新增書時搜尋封面用；測試換成假的，不打網路。
final bookSearchServiceProvider = Provider<BookSearchService>(
  (ref) => BookSearchService(),
);

/// 接案雷達（2026-12-10）：關鍵字、找到的貼文、Threads／Telegram 金鑰。
final jobRadarRepositoryProvider = Provider<JobRadarRepository>(
  (ref) => JobRadarRepository(ref.watch(keyValueStoreProvider)),
);

/// 接案雷達打 Threads／Telegram 用；測試換成假的，不打網路。
final jobRadarServiceProvider = Provider<JobRadarService>(
  (ref) => JobRadarService(),
);

final fitnessRepositoryProvider = Provider<FitnessRepository>(
  (ref) => FitnessRepository(ref.watch(keyValueStoreProvider)),
);

final errorLogRepositoryProvider = Provider<ErrorLogRepository>(
  (ref) => ErrorLogRepository(ref.watch(keyValueStoreProvider)),
);

final syncLogRepositoryProvider = Provider<SyncLogRepository>(
  (ref) => SyncLogRepository(ref.watch(keyValueStoreProvider)),
);

final historyRepositoryProvider = Provider<HistoryRepository>(
  (ref) => HistoryRepository(
    ref.watch(keyValueStoreProvider),
    // 給了來源，第一次讀取時會把 En 資料夾那邊的舊紀錄搬進來。
    seed: WordSeedLoader(),
  ),
);

/// 資料版本號。任何寫入之後就加一。
///
/// 為什麼需要它：測驗頁是用 push 疊在首頁上面的，首頁並沒有被銷毀，
/// 所以 autoDispose 不會觸發，回到首頁時看到的還是舊數字。
/// 讓每個讀資料的 provider 都 watch 這個號碼，寫入後畫面就會自己重算。
final dataRevisionProvider = StateProvider<int>((ref) => 0);

/// 時間來源。測試時換掉這個就能固定「現在」。
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// 發音。測驗頁跟單字詳情頁共用同一顆，不要每個畫面各自建一個
/// `FlutterTts` 實例——同時有兩個實例在背景初始化，Web 上偶爾會搶著
/// 註冊同一個瀏覽器 SpeechSynthesis 事件，聲音會怪怪的。
///
/// 語言／音調要先從 `app_defaults.yaml` 讀出來才能建立實例，所以是
/// `FutureProvider`，讀取端用 `ref.read(ttsServiceProvider.future)`。
final ttsServiceProvider = FutureProvider<TtsService>((ref) async {
  final defaults = await loadTtsDefaults();
  return TtsService(
    language: defaults.language,
    languageJa: defaults.languageJa,
    pitch: defaults.pitch,
  );
});

/// YouTube API 金鑰。原本堅持只放記憶體、不寫進 localStorage
/// （2026-09-22），後來使用者覺得每次重新整理都要重貼太麻煩，改成存
/// `KeyValueStore`／localStorage，但帶效期（現在是一週）會自動過期
/// （2026-09-23 使用者決定，見 `data/repositories/yt_api_key_store.dart`）
/// ——不是永久留著，兩邊各退一步。這裡的初始值預設是 null，真正「有
/// 存過、還沒過期」的值是在 `main.dart` 用 `overrideWith` 蓋進來的；
/// 存新金鑰／清除金鑰時，畫面層要自己再呼叫一次 [YtApiKeyStore] 同步
/// 寫回本機，這個 provider 本身不會自動幫你寫（它只是純記憶體狀態，
/// 跟開機時讀一次是兩件事）。
final ytApiKeyProvider = StateProvider<String?>((ref) => null);

/// 訂閱人數多久重新問一次 API，天數，使用者在設定頁調（2026-09-29 使用者
/// 要求：預設一天一輪，見 `YtStatsRefreshSettingStore`）。跟 [ytApiKeyProvider]
/// 同一套模式：記憶體 provider 讓畫面即時反映，實際持久化交給 store，
/// 開機時 `main.dart` 讀一次存進去的值 override 進來。
/// 交易&自律的 USDT → 台幣匯率，開機時從 [UsdtTwdRateStore] 讀出來
/// override，設定頁改了直接更新這個。
final usdtTwdRateProvider = StateProvider<double>(
  (ref) => UsdtTwdRateStore.defaultRate,
);

final ytStatsRefreshDaysProvider = StateProvider<int>(
  (ref) => YtStatsRefreshSettingStore.defaultDays,
);

/// 更新頻率調了但還沒按「儲存」（2026-09-29 使用者要求：離開設定頁前
/// 要提醒，不然調完忘記存，改動就白調了）。設定頁自己在草稿值改變、
/// 儲存成功時更新這個旗標，`OtherSettingsPage` 用 [PopScope] 攔截返回。
final ytStatsRefreshDirtyProvider = StateProvider<bool>((ref) => false);

/// 點影片要內嵌播放還是開新分頁去 YouTube，使用者在設定頁調
/// （2026-09-30 使用者要求：預設內嵌，不用每次都跳出去開新分頁；跟
/// [ytApiKeyProvider] 同一套模式，開機時 `main.dart` 讀一次存進去的值
/// override 進來）。
final ytVideoOpenModeProvider = StateProvider<YtVideoOpenMode>(
  (ref) => YtVideoOpenModeStore.defaultMode,
);

/// YT 顯示設定（依影片顯示抓不抓冷藏、頻道頁捲動條、回到最上面），
/// 2026-10-12 使用者要求、跨裝置同步。開機時 `main.dart` 從
/// [YtDisplayPrefsStore] 讀一次 override 進來；同步帶回新的也會更新這個。
final ytDisplayPrefsProvider = StateProvider<YtDisplayPrefs>(
  (ref) => YtDisplayPrefs.defaults,
);

/// 底部浮動分頁列的設定（2026-10-14，跨裝置同步）。開機時 `main.dart`
/// 從 [NavBarPrefsStore] 讀一次 override 進來；同步帶回新的也會更新。
final navBarPrefsProvider = StateProvider<NavBarPrefs>(
  (ref) => NavBarPrefs.defaults,
);

/// YT 播放清單（2026-10-14，含刪掉的墓碑；畫面用
/// [YtPlaylistStore.visible]）。開機時讀一次，改了同時寫回本機。
final ytPlaylistsProvider = StateProvider<List<YtPlaylist>>(
  (ref) => [YtPlaylist.emptyLater()],
);

/// 日文首頁要不要顯示「今天進度」那一圈（2026-10-05 使用者要求：預設
/// 隱藏，設定裡可以打開）。
final jpShowProgressRingProvider = StateProvider<bool>(
  (ref) => JpHomeRingStore.defaultShow,
);

/// 音樂功能的全部資料（2026-10-19，見 [MusicData]）。改的時候用
/// `MusicActions`，會一起存檔。
final musicDataProvider = StateProvider<MusicData>((ref) => MusicData.empty);

/// 記帳的最近記帳、明細每一條要不要顯示備註（2026-11-04，預設顯示），見
/// [LedgerShowNoteStore]。
final ledgerShowNoteProvider = StateProvider<bool>(
  (ref) => LedgerShowNoteStore.defaultValue,
);

/// 記帳：要不要用「已確認」功能（2026-11-11，預設開），見 [LedgerConfirmStore]。
final ledgerConfirmOnProvider = StateProvider<bool>(
  (ref) => LedgerConfirmStore.defaultValue,
);

/// 記帳：列表每一條大字顯示分類還是商家（2026-11-11，預設分類），見 [LedgerRowTitleStore]。
final ledgerRowTitleProvider = StateProvider<String>(
  (ref) => LedgerRowTitleStore.defaultValue,
);

/// 記帳：USDT 粗估匯率（2026-11-11，預設 32.6），見 [LedgerUsdtRateStore]。
final ledgerUsdtRateProvider = StateProvider<double>(
  (ref) => LedgerUsdtRateStore.defaultValue,
);

/// 記帳：金額是 110 或 1100 時問要不要改成菸酒（2026-11-10，預設開），見 [LedgerSinAskStore]。
final ledgerSinAskProvider = StateProvider<bool>(
  (ref) => LedgerSinAskStore.defaultValue,
);

/// 音樂點歌怎麼播（2026-10-19，預設轉到 YouTube），見 [MusicPlayModeStore]。
final musicPlayModeProvider = StateProvider<MusicPlayMode>(
  (ref) => MusicPlayModeStore.defaultMode,
);

/// 音樂的播放紀錄（影片 id → 每一次播放），見 [MusicPlayLogStore]。
final musicPlayLogProvider = StateProvider<Map<String, List<MusicPlay>>>(
  (ref) => const {},
);

/// 音樂的異動紀錄（加了哪首、改了什麼…），見 [MusicEventLogStore]。
final musicEventLogProvider = StateProvider<List<MusicEvent>>(
  (ref) => const [],
);

/// 音樂裡有的影片 id（YT 管理每一列看這份決定要不要標 ♫，查一下就知道）。
final musicVideoIdsProvider = Provider<Set<String>>(
  (ref) => ref.watch(musicDataProvider).videoIds,
);

/// 音樂分類裡標成「歌曲」的影片 id（2026-10-16，見 [YtVideoSongStore]）。
final ytVideoSongsProvider = StateProvider<Set<String>>((ref) => const {});

/// 幣圈影片的準度評價（2026-11-11，見 [YtVideoRatingStore]）：影片 id → 紀錄。
final ytVideoRatingsProvider = StateProvider<Map<String, YtVideoRating>>(
  (ref) => const {},
);

/// 五十音櫻花樹用哪種畫法（2026-10-16 使用者要求：預設 GPT 圖版，原本那
/// 版保留可以切回去）。
final jpLightStyleProvider = StateProvider<JpLightStyle>(
  (ref) => JpLightStyleStore.defaultStyle,
);

/// 內嵌播放器要用下滑收合式還是可拖曳/可收合浮動視窗，使用者在設定頁調
/// （2026-09-30 使用者要求：兩種都留著讓使用者自己選，同一套模式）。
final ytEmbedPlayerStyleProvider = StateProvider<YtEmbedPlayerStyle>(
  (ref) => YtEmbedPlayerStyleStore.defaultStyle,
);

/// 使用者選的 App Logo 資產路徑，null＝沒選過、用預設的
/// `assets/images/app_logo/logo.png`（2026-09-29 使用者要求：設定頁能換
/// Logo，見 `AppLogoStore`／`app_logo_loader.dart`）。
final appLogoAssetProvider = StateProvider<String?>((ref) => null);

/// 剛結束那一輪的成績，給結果頁讀。
/// 不用 autoDispose，因為從測驗頁跳到結果頁的過程中測驗頁會被銷毀。
final lastRoundProvider = StateProvider<RoundResult?>((ref) => null);

/// R2 bucket 名稱，跟 [libraryTagOrderProvider] 同理，讀
/// `app_defaults.yaml` 要非同步，main() 先讀好用 overrideWithValue 注入。
final r2BucketNameProvider = Provider<String>((ref) {
  throw UnimplementedError('請在 main() 用 overrideWithValue 注入');
});

/// R2 同步憑證，跟 [ytApiKeyProvider] 同一套模式（記憶體 provider 讓
/// 畫面即時反應，`main()` 開機時讀一次本機存的值灌進來），但**沒有
/// 過期時間**——見 `data/cloud/r2_credentials_store.dart` 的說明，這把
/// 是要長期用來同步的，不能跟 YT 金鑰一樣常常過期。存新憑證／清除，
/// 畫面層要自己同時呼叫 `R2CredentialsStore` 寫回本機，這個 provider
/// 不會自動幫你同步寫入。
final r2CredentialsProvider = StateProvider<R2Credentials?>((ref) => null);

/// App 首頁用今日儀表板還是圖示格（2026-10-05 使用者要求，預設儀表板）。
final appHomeStyleProvider = StateProvider<AppHomeStyle>(
  (ref) => AppHomeStyleStore.defaultStyle,
);

/// 英文／日文首頁卡片順序（2026-10-05 使用者要求可以自己調、要能同步）。
/// 參數是 `en` 或 `jp`。看 [dataRevisionProvider]：排序頁存檔、雲端同步
/// 拉到別台裝置的新順序之後都會加號碼，首頁就重排。還沒讀到前是 null，
/// 首頁先用預設順序。
final homeCardOrderProvider = FutureProvider.autoDispose
    .family<List<String>?, String>((ref, track) async {
      ref.watch(dataRevisionProvider);
      return HomeCardOrderStore(ref.watch(keyValueStoreProvider), track).load();
    });
