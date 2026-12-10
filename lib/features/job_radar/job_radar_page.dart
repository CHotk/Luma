import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_bottom_nav.dart' show FloatingNavInset;
import '../../app/providers.dart';
import '../../app/theme/colors.dart';
import '../../app/theme/spacing.dart';
import '../../data/external_link.dart';
import '../../data/services/job_radar_service.dart';
import '../../domain/models/job_radar.dart';
import '../../shared/widgets/ambient_background.dart';
import '../../shared/widgets/app_notice.dart';
import '../../shared/widgets/app_side_drawer.dart';
import '../../shared/widgets/app_top_bar.dart';
import '../../shared/widgets/glass_card.dart';
import 'job_radar_sheets.dart';

/// 這頁開著時多久自動搜一次。Threads 搜尋有次數上限，一小時一次很安全。
const jobRadarAutoEvery = Duration(minutes: 60);

/// 接案雷達（2026-12-10）：用關鍵字搜 Threads，找到新的貼文推到 Telegram，
/// 使用者自己點開去留言；也可以直接從這裡發一篇 Threads。
///
/// 使用者要的是最小可行版（「不要五版設計稿，隨便一版就好」），所以只有
/// 一頁：關鍵字、找到的貼文（新的／已留言／略過）、金鑰設定、發文。不用
/// 後台：頁面開著才會自動搜（[jobRadarAutoEvery]）。
class JobRadarPage extends ConsumerStatefulWidget {
  const JobRadarPage({super.key});

  @override
  ConsumerState<JobRadarPage> createState() => _JobRadarPageState();
}

class _JobRadarPageState extends ConsumerState<JobRadarPage> {
  List<JobKeyword> _keywords = const [];
  List<JobHit> _hits = const [];
  String _threadsToken = '';
  String _tgToken = '';
  String _tgChat = '';
  DateTime? _lastCheck;
  bool _loaded = false;
  bool _checking = false;
  JobHitStatus _view = JobHitStatus.fresh;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load(autoCheck: true);
    _timer = Timer.periodic(jobRadarAutoEvery, (_) => _check(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _ready => _threadsToken.isNotEmpty && _keywords.isNotEmpty;

  Future<void> _load({bool autoCheck = false}) async {
    final repo = ref.read(jobRadarRepositoryProvider);
    final keywords = await repo.loadKeywords();
    final hits = await repo.loadHits();
    final tt = await repo.threadsToken();
    final bt = await repo.telegramToken();
    final bc = await repo.telegramChatId();
    final last = await repo.lastCheck();
    if (!mounted) return;
    setState(() {
      _keywords = keywords;
      _hits = hits;
      _threadsToken = tt;
      _tgToken = bt;
      _tgChat = bc;
      _lastCheck = last;
      _loaded = true;
    });
    // 一打開，距離上次搜超過間隔就先搜一次。
    if (autoCheck &&
        _ready &&
        (last == null ||
            DateTime.now().difference(last) >= jobRadarAutoEvery)) {
      await _check(silent: true);
    }
  }

  Future<void> _check({bool silent = false}) async {
    if (_checking || !mounted) return;
    if (!_ready) {
      if (!silent) {
        await showAppNotice(
          context,
          _threadsToken.isEmpty ? '先到設定填 Threads token' : '先加一個關鍵字',
          isError: true,
        );
      }
      return;
    }
    setState(() => _checking = true);
    final r = await runJobRadarCheck(
      ref.read(jobRadarRepositoryProvider),
      ref.read(jobRadarServiceProvider),
    );
    if (!mounted) return;
    setState(() => _checking = false);
    await _load();
    if (!mounted) return;
    if (r.errors.isNotEmpty) {
      await showAppNotice(
        context,
        '有些沒搜成功',
        detail: r.errors.join('\n'),
        isError: true,
      );
    } else if (!silent || r.fresh > 0) {
      await showAppNotice(
        context,
        r.fresh == 0 ? '沒有新的貼文' : '找到 ${r.fresh} 篇新的',
        detail: r.notified > 0 ? '已推 ${r.notified} 則到 Telegram' : null,
      );
    }
  }

  Future<void> _addKeyword() async {
    final w = await askJobKeyword(context);
    if (w == null || !mounted) return;
    final ok = await ref.read(jobRadarRepositoryProvider).addKeyword(w);
    if (!mounted) return;
    if (!ok) {
      await showAppNotice(context, '「${w.trim()}」已經有了', isError: true);
      return;
    }
    await _load();
  }

  Future<void> _removeKeyword(JobKeyword k) async {
    await ref.read(jobRadarRepositoryProvider).deleteKeyword(k.id);
    await _load();
  }

  Future<void> _setStatus(JobHit h, JobHitStatus s) async {
    await ref.read(jobRadarRepositoryProvider).setStatus(h.id, s);
    await _load();
  }

  Future<void> _openSettings() async {
    await showJobRadarSettings(context);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(dataRevisionProvider, (_, _) => _load());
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
                  title: '接案雷達',
                  titleIcon: Icons.radar_rounded,
                  titleIconColor: AppColors.radarAccent,
                  showBack: false,
                  actions: [
                    _TopIcon(
                      icon: Icons.edit_note_rounded,
                      tooltip: '發一篇 Threads',
                      onTap: () => showJobRadarCompose(context),
                    ),
                    _TopIcon(
                      icon: Icons.key_rounded,
                      tooltip: '金鑰設定',
                      onTap: _openSettings,
                    ),
                  ],
                ),
                const SizedBox(height: Gap.sm),
                Expanded(
                  child: !_loaded
                      ? const Center(
                          child: CircularProgressIndicator.adaptive(),
                        )
                      : _body(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final shown = _hits.where((h) => h.status == _view).toList();
    final counts = {
      for (final s in JobHitStatus.values)
        s: _hits.where((h) => h.status == s).length,
    };
    return ListView(
      padding: EdgeInsets.only(bottom: FloatingNavInset.of(context) + Gap.lg),
      children: [
        if (_threadsToken.isEmpty || _tgToken.isEmpty || _tgChat.isEmpty)
          _SetupCard(
            threadsMissing: _threadsToken.isEmpty,
            telegramMissing: _tgToken.isEmpty || _tgChat.isEmpty,
            onOpen: _openSettings,
          ),
        _CheckBar(
          lastCheck: _lastCheck,
          checking: _checking,
          onCheck: () => _check(),
        ),
        const SizedBox(height: Gap.md),
        const _Label('關鍵字'),
        const SizedBox(height: Gap.xs),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final k in _keywords)
              InputChip(
                label: Text(k.word),
                onDeleted: () => _removeKeyword(k),
                deleteButtonTooltipMessage: '刪掉「${k.word}」',
              ),
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: const Text('關鍵字'),
              onPressed: _addKeyword,
            ),
          ],
        ),
        const SizedBox(height: Gap.xs),
        const Text(
          'Threads 規定：App 還沒通過「關鍵字搜尋」審核前，只搜得到你自己的貼文。',
          style: TextStyle(fontSize: 11.5, color: AppColors.ink3),
        ),
        const SizedBox(height: Gap.md),
        SegmentedButton<JobHitStatus>(
          showSelectedIcon: false,
          segments: [
            for (final s in JobHitStatus.values)
              ButtonSegment(
                value: s,
                label: Text('${_statusLabel(s)} ${counts[s]}'),
              ),
          ],
          selected: {_view},
          onSelectionChanged: (v) => setState(() => _view = v.first),
        ),
        const SizedBox(height: Gap.md),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Gap.xl),
            child: Text(
              switch (_view) {
                JobHitStatus.fresh =>
                  _hits.isEmpty ? '還沒找到貼文，按「立即搜尋」試試' : '新的都處理完了',
                JobHitStatus.replied => '還沒有留言過的',
                JobHitStatus.skipped => '沒有略過的',
              },
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.ink3),
            ),
          )
        else
          for (final h in shown) ...[
            _HitCard(hit: h, onStatus: (s) => _setStatus(h, s)),
            const SizedBox(height: Gap.sm),
          ],
      ],
    );
  }
}

String _statusLabel(JobHitStatus s) => switch (s) {
  JobHitStatus.fresh => '新的',
  JobHitStatus.replied => '已留言',
  JobHitStatus.skipped => '略過',
};

/// 「3 分鐘前」這種說法。
String jobRadarAgo(DateTime t, DateTime now) {
  final d = now.difference(t);
  if (d.inMinutes < 1) return '剛剛';
  if (d.inHours < 1) return '${d.inMinutes} 分鐘前';
  if (d.inDays < 1) return '${d.inHours} 小時前';
  if (d.inDays < 30) return '${d.inDays} 天前';
  return '${t.year}/${t.month}/${t.day}';
}

class _TopIcon extends StatelessWidget {
  const _TopIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    icon: Icon(icon, size: 23),
    color: AppColors.radarAccent,
    tooltip: tooltip,
    padding: EdgeInsets.zero,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 34, minHeight: 32),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: AppColors.ink2,
    ),
  );
}

class _SetupCard extends StatelessWidget {
  const _SetupCard({
    required this.threadsMissing,
    required this.telegramMissing,
    required this.onOpen,
  });

  final bool threadsMissing;
  final bool telegramMissing;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.md),
    child: GlassCard(
      onTap: onOpen,
      child: Row(
        children: [
          const Icon(Icons.key_rounded, color: AppColors.mid),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '還沒設定好',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                if (threadsMissing)
                  const Text(
                    '・Threads token：沒有它搜不了、發不了文',
                    style: TextStyle(fontSize: 12.5, color: AppColors.ink2),
                  ),
                if (telegramMissing)
                  const Text(
                    '・Telegram 機器人：沒有它只會列在這頁，不會通知你',
                    style: TextStyle(fontSize: 12.5, color: AppColors.ink2),
                  ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.ink3),
        ],
      ),
    ),
  );
}

class _CheckBar extends StatelessWidget {
  const _CheckBar({
    required this.lastCheck,
    required this.checking,
    required this.onCheck,
  });

  final DateTime? lastCheck;
  final bool checking;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final last = lastCheck;
    return GlassCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  last == null
                      ? '還沒搜過'
                      : '上次搜尋：${jobRadarAgo(last, DateTime.now())}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '這頁開著時每 ${jobRadarAutoEvery.inMinutes} 分鐘自動搜一次',
                  style: const TextStyle(fontSize: 12, color: AppColors.ink3),
                ),
              ],
            ),
          ),
          const SizedBox(width: Gap.sm),
          FilledButton.icon(
            onPressed: checking ? null : onCheck,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.radarAccent,
              foregroundColor: AppColors.radarAccentInk,
            ),
            icon: checking
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.search_rounded, size: 18),
            label: Text(checking ? '搜尋中' : '立即搜尋'),
          ),
        ],
      ),
    );
  }
}

class _HitCard extends StatelessWidget {
  const _HitCard({required this.hit, required this.onStatus});

  final JobHit hit;
  final ValueChanged<JobHitStatus> onStatus;

  @override
  Widget build(BuildContext context) {
    final when = hit.postedAt ?? hit.foundAt;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  '@${hit.username}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: Gap.sm),
              Text(
                jobRadarAgo(when, DateTime.now()),
                style: const TextStyle(fontSize: 12, color: AppColors.ink3),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.radarAccent.withValues(alpha: .15),
                  borderRadius: BorderRadius.circular(Radii.chip),
                ),
                child: Text(
                  hit.keyword,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.radarAccent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.xs),
          Text(
            hit.text.isEmpty ? '（沒有文字）' : hit.text,
            maxLines: 8,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, height: 1.45),
          ),
          const SizedBox(height: Gap.sm),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (hit.permalink.isNotEmpty)
                FilledButton.tonalIcon(
                  // 手機 Safari 要在點擊裡同步開，不能 await。
                  onPressed: () => openExternalUrlSync(hit.permalink),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('開啟去留言'),
                ),
              if (hit.status != JobHitStatus.replied)
                OutlinedButton(
                  onPressed: () => onStatus(JobHitStatus.replied),
                  child: const Text('已留言'),
                ),
              if (hit.status != JobHitStatus.skipped)
                OutlinedButton(
                  onPressed: () => onStatus(JobHitStatus.skipped),
                  child: const Text('略過'),
                ),
              if (hit.status != JobHitStatus.fresh)
                TextButton(
                  onPressed: () => onStatus(JobHitStatus.fresh),
                  child: const Text('放回新的'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
