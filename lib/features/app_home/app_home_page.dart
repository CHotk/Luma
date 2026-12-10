import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_bottom_nav.dart' show FloatingNavInset;
import '../../app/providers.dart';
import '../../app/theme/colors.dart';
import '../../app/theme/spacing.dart';
import '../../app/theme/typography.dart';
import '../../data/repositories/app_home_style_store.dart';
import '../../data/repositories/home_card_order_store.dart';
import '../../shared/small_asset.dart';
import '../../shared/widgets/ambient_background.dart';
import '../../shared/widgets/app_side_drawer.dart';
import '../../shared/widgets/app_top_bar.dart';
import '../../shared/widgets/glass_card.dart';
import '../../shared/widgets/q_bounce.dart';
import '../../shared/widgets/track_switcher.dart';
import '../settings/home_card_order_page.dart' show HomeCard;
import 'app_home_dashboard.dart';

/// 首頁圖示格有哪些功能（id、名稱），順序就是沒排過時的預設順序。設定
/// 頁「功能順序」排序用（2026-10-06 使用者要求：像 YT 分類順序那樣可以
/// 自己調）；id 要跟 [AppHomePage] 裡每一格的 `id` 一致。
const appHomeCards = <HomeCard>[
  (id: 'language', label: '語言學習'),
  (id: 'diary', label: '日記'),
  (id: 'yt', label: 'YT 頻道'),
  (id: 'music', label: '音樂'),
  (id: 'ledger', label: '記帳'),
  (id: 'fitness', label: '健身'),
  (id: 'crypto', label: '交易&自律'),
  (id: 'debt', label: '負債管理'),
  (id: 'i88', label: 'i88'),
  (id: 'smoking', label: '抽菸記錄'),
  (id: 'drinking', label: '喝酒記錄'),
  (id: 'bookshelf', label: '書櫃'),
  (id: 'jobRadar', label: '接案雷達'),
  (id: 'sync', label: '多裝置同步'),
  (id: 'debug', label: '除錯'),
];

/// 整個 App 的首頁（2026-09-24 使用者要求：功能變多了，不想一打開就
/// 是語言學習）。設計稿 `design-history/已選擇完成/首頁設計/01_圖示格啟動器(主流).html`
/// 定案：像手機桌面的圖示格，每個功能一格，圖示沿用側邊選單那組
/// （`assets/images/nav_icons/`，沒有圖的退回內建圖示），風格跟其他頁面
/// 一樣用毛玻璃卡片。
class AppHomePage extends ConsumerWidget {
  const AppHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(appHomeStyleProvider);
    final items = <_HomeItem>[
      _HomeItem(
        id: 'language',
        label: '語言學習',
        icon: Icons.school_rounded,
        imageAsset: 'assets/images/nav_icons/language.png',
        color: AppColors.accent,
        // 跟以前開機畫面一樣進上次用的軌道（英文／日文）。
        onTap: () async {
          final last = await ref
              .read(settingsRepositoryProvider)
              .loadLastTrack();
          final track = last == LearningTrack.ja.name
              ? LearningTrack.ja
              : LearningTrack.en;
          if (context.mounted) context.go(track.homeRoute);
        },
      ),
      const _HomeItem(
        id: 'diary',
        label: '日記',
        icon: Icons.auto_stories_rounded,
        imageAsset: 'assets/images/nav_icons/diary.png',
        color: AppColors.diaryAccent,
        route: '/diary',
      ),
      const _HomeItem(
        id: 'yt',
        label: 'YT 頻道',
        icon: Icons.subscriptions_rounded,
        imageAsset: 'assets/images/nav_icons/yt_tracker.png',
        color: AppColors.ytAccent,
        route: '/yt-tracker',
      ),
      // 音樂（2026-10-19 做好，2026-10-20 使用者回報首頁格子漏了它）。
      const _HomeItem(
        id: 'music',
        label: '音樂',
        icon: Icons.library_music_rounded,
        color: Color(0xFFFF6FAE), // 跟音樂功能的粉紅（musicPink）一樣
        route: '/music',
      ),
      const _HomeItem(
        id: 'ledger',
        label: '記帳',
        icon: Icons.receipt_long_outlined,
        color: Color(0xFF5FE0A8),
        route: '/ledger',
      ),
      const _HomeItem(
        id: 'fitness',
        label: '健身',
        icon: Icons.fitness_center_rounded,
        imageAsset: 'assets/images/nav_icons/fitness.png',
        color: Color(0xFFF2A65A),
        route: '/fitness',
      ),
      const _HomeItem(
        id: 'crypto',
        label: '交易&自律',
        icon: Icons.candlestick_chart_outlined,
        color: Color(0xFFF7931A),
        route: '/crypto-watch',
      ),
      const _HomeItem(
        id: 'debt',
        label: '負債管理',
        icon: Icons.account_balance_wallet_outlined,
        color: Color(0xFFFF9F7A),
        route: '/debt',
      ),
      const _HomeItem(
        id: 'i88',
        label: 'i88',
        icon: Icons.casino_outlined,
        color: Color(0xFFE08F5F),
        route: '/i88',
      ),
      const _HomeItem(
        id: 'smoking',
        label: '抽菸記錄',
        icon: Icons.smoking_rooms_outlined,
        color: Color(0xFFB0B7C3),
        route: '/smoking-log',
      ),
      const _HomeItem(
        id: 'drinking',
        label: '喝酒記錄',
        icon: Icons.local_bar_outlined,
        color: Color(0xFFE0607E),
        route: '/drinking-log',
      ),
      const _HomeItem(
        id: 'bookshelf',
        label: '書櫃',
        icon: Icons.auto_stories_outlined,
        color: AppColors.bookAccent,
        route: '/bookshelf',
      ),
      const _HomeItem(
        id: 'jobRadar',
        label: '接案雷達',
        icon: Icons.radar_rounded,
        color: AppColors.radarAccent,
        route: '/job-radar',
      ),
      const _HomeItem(
        id: 'sync',
        label: '多裝置同步',
        icon: Icons.cloud_outlined,
        color: Color(0xFF7ED6D0),
        route: '/sync',
      ),
      const _HomeItem(
        id: 'debug',
        label: '除錯',
        icon: Icons.bug_report_outlined,
        imageAsset: 'assets/images/nav_icons/debug.png',
        color: Color(0xFFB39DDB),
        route: '/debug-log',
      ),
    ];
    // 照設定頁排好的順序（存的是 id；新加的功能接在最後，見
    // [applyHomeCardOrder]）。
    final byId = {for (final item in items) item.id: item};
    final ordered = [
      for (final id in applyHomeCardOrder([
        for (final c in appHomeCards) c.id,
      ], ref.watch(homeCardOrderProvider('app')).valueOrNull))
        if (byId[id] case final item?) item,
    ];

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
                const AppTopBar(
                  title: 'Lume',
                  titleIcon: Icons.home_rounded,
                  showBack: false,
                ),
                const SizedBox(height: Gap.lg),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(
                      bottom: FloatingNavInset.of(context),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_dateLabel(DateTime.now()), style: AppText.note),
                        const SizedBox(height: Gap.md),
                        // 首頁樣式設定裡可以切（2026-10-05；2026-10-06 起預設圖示格）。
                        if (style == AppHomeStyle.dashboard)
                          const AppHomeDashboard()
                        else
                          GridView.count(
                            crossAxisCount: 3,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: Gap.md,
                            crossAxisSpacing: Gap.md,
                            childAspectRatio: 0.95,
                            children: [
                              for (final item in ordered) _HomeTile(item: item),
                            ],
                          ),
                        const SizedBox(height: Gap.lg),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _dateLabel(DateTime d) {
  const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  return '${d.year} 年 ${d.month} 月 ${d.day} 日・週${weekdays[d.weekday - 1]}';
}

class _HomeItem {
  const _HomeItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.color,
    this.imageAsset,
    this.route,
    this.onTap,
  });

  final String id;
  final String label;
  final IconData icon;
  final String? imageAsset;
  final Color color;
  final String? route;
  final Future<void> Function()? onTap;
}

/// 首頁圖示格的一格。圖示框跟圖示大小跟著這一格的大小走（2026-10-12
/// 使用者回報：圖示太小、也不會跟著畫面比例縮放）：原本寫死 52／28，
/// 手機上偏小、平板或電腦上格子變大圖示卻不變。現在圖示框約佔格子寬的
/// 六成（也不超過高度的一半多，留位置給名稱），圖示佔框的六成。
/// nav_icons 的小圖是 128px，放到最大 64 也還清楚。
class _HomeTile extends StatelessWidget {
  const _HomeTile({required this.item});

  final _HomeItem item;

  @override
  Widget build(BuildContext context) {
    // 點了先 Q 彈一下，等彈到一半多再換頁，不然一下就跳走看不到
    // （2026-10-12 使用者要求）。
    return QBounce(
      child: Builder(
        builder: (tileContext) => _card(tileContext, () async {
          QBounce.maybeOf(tileContext)?.play();
          await Future<void>.delayed(QBounce.settleDelay);
          if (!tileContext.mounted) return;
          if (item.onTap != null) {
            item.onTap!();
          } else {
            tileContext.go(item.route!);
          }
        }),
      ),
    );
  }

  Widget _card(BuildContext context, VoidCallback onTap) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, c) {
          // 格子很矮時以高度為準，不讓 clamp 的上限比下限還小。
          final box = [
            c.maxWidth * 0.62,
            c.maxHeight * 0.58,
            104.0,
          ].reduce((a, b) => a < b ? a : b).clamp(36.0, 104.0);
          final icon = (box * 0.6).clamp(28.0, 64.0);
          final font = (box * 0.19).clamp(12.5, 16.0);
          final fallback = Icon(item.icon, size: icon, color: item.color);
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: box,
                height: box,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(box * 0.3),
                  border: Border.all(color: item.color.withValues(alpha: 0.4)),
                ),
                alignment: Alignment.center,
                child: item.imageAsset == null
                    ? fallback
                    // 縮小版圖示（見 `small_asset.dart`），沒有就退回原圖。
                    : Image.asset(
                        smallAssetFor(item.imageAsset!),
                        width: icon,
                        height: icon,
                        color: item.color,
                        errorBuilder: (context, error, stack) => Image.asset(
                          item.imageAsset!,
                          width: icon,
                          height: icon,
                          color: item.color,
                          errorBuilder: (context, error, stack) => fallback,
                        ),
                      ),
              ),
              SizedBox(height: box * 0.14),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: font,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
