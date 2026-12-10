import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/colors.dart';
import '../../app/theme/spacing.dart';
import '../../data/services/job_radar_service.dart';
import '../../shared/widgets/app_confirm_dialog.dart';
import '../../shared/widgets/app_notice.dart';

/// Threads 一篇最多 500 字。
const threadsMaxChars = 500;

Future<void> _sheet(BuildContext context, Widget child) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.radarSheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => child,
    );

/// 問一個新關鍵字；取消回 null。
Future<String?> askJobKeyword(BuildContext context) {
  final ctl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (dc) => AlertDialog(
      backgroundColor: const Color(0xFF1A1A24),
      title: const Text('加關鍵字', textAlign: TextAlign.center),
      content: TextField(
        controller: ctl,
        autofocus: true,
        decoration: const InputDecoration(hintText: '例如：外包、找工程師、Flutter'),
        onSubmitted: (v) => Navigator.pop(dc, v),
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(dc, ctl.text),
          child: const Text('加入'),
        ),
      ],
    ),
  );
}

/// 金鑰設定：Threads token、Telegram 機器人 token、對話 id。只存本機。
Future<void> showJobRadarSettings(BuildContext context) =>
    _sheet(context, const _SettingsSheet());

class _SettingsSheet extends ConsumerStatefulWidget {
  const _SettingsSheet();

  @override
  ConsumerState<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<_SettingsSheet> {
  final _threads = TextEditingController();
  final _bot = TextEditingController();
  final _chat = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    () async {
      final repo = ref.read(jobRadarRepositoryProvider);
      final t = await repo.threadsToken();
      final b = await repo.telegramToken();
      final c = await repo.telegramChatId();
      if (!mounted) return;
      _threads.text = t;
      _bot.text = b;
      _chat.text = c;
    }();
  }

  @override
  void dispose() {
    _threads.dispose();
    _bot.dispose();
    _chat.dispose();
    super.dispose();
  }

  Future<void> _save() => ref
      .read(jobRadarRepositoryProvider)
      .saveCredentials(
        threadsToken: _threads.text,
        telegramToken: _bot.text,
        telegramChatId: _chat.text,
      );

  /// 提示不等它消失：不然轉圈會一直轉到提示收掉，按鈕這段時間都按不了。
  void _say(String msg, {String? detail, bool isError = false}) =>
      unawaited(showAppNotice(context, msg, detail: detail, isError: isError));

  /// 跑一個要網路的動作：轉圈、錯誤用提示講。
  Future<void> _run(Future<void> Function(JobRadarService api) f) async {
    setState(() => _busy = true);
    try {
      await f(ref.read(jobRadarServiceProvider));
    } on Exception catch (e) {
      if (mounted) _say('$e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _findChat() => _run((api) async {
    final bot = _bot.text.trim();
    if (bot.isEmpty) {
      _say('先貼上機器人 token', isError: true);
      return;
    }
    final id = await api.findTelegramChatId(bot);
    if (!mounted) return;
    if (id == null) {
      _say('還找不到', detail: '先在 Telegram 對你的機器人傳一句話（例如 hi），再按一次', isError: true);
      return;
    }
    _chat.text = id;
    await _save();
    if (mounted) _say('抓到了，已存好');
  });

  Future<void> _test() => _run((api) async {
    final bot = _bot.text.trim();
    final chat = _chat.text.trim();
    if (bot.isEmpty || chat.isEmpty) {
      _say('機器人 token 跟對話 id 都要有', isError: true);
      return;
    }
    await api.sendTelegram(bot, chat, '🔎 接案雷達：測試訊息，收到就代表設定好了');
    await _save();
    if (mounted) _say('已傳出，去 Telegram 看看');
  });

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Gap.screenSide,
        Gap.md,
        Gap.screenSide,
        Gap.xl + inset,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '金鑰設定',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              if (_busy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: Gap.xs),
          const Text(
            '只存在這台裝置，不會同步到雲端。',
            style: TextStyle(fontSize: 12, color: AppColors.ink3),
          ),
          const SizedBox(height: Gap.lg),
          const _H('Threads'),
          _Field(ctl: _threads, label: 'Threads access token', secret: true),
          const _Hint('到 Meta for Developers 建 App、加 Threads 用例，用你的帳號授權後拿到。'),
          const SizedBox(height: Gap.lg),
          const _H('Telegram 通知'),
          _Field(ctl: _bot, label: '機器人 token（@BotFather 給的）', secret: true),
          const SizedBox(height: Gap.sm),
          Row(
            children: [
              Expanded(
                child: _Field(ctl: _chat, label: '對話 id'),
              ),
              const SizedBox(width: Gap.sm),
              OutlinedButton(
                onPressed: _busy ? null : _findChat,
                child: const Text('自動抓'),
              ),
            ],
          ),
          const _Hint('先在 Telegram 對你的機器人傳一句話（例如 hi），再按「自動抓」。'),
          const SizedBox(height: Gap.sm),
          OutlinedButton.icon(
            onPressed: _busy ? null : _test,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: const Text('傳一則測試訊息'),
          ),
          const SizedBox(height: Gap.lg),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.radarAccent,
              foregroundColor: AppColors.radarAccentInk,
            ),
            onPressed: () async {
              await _save();
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('儲存'),
          ),
        ],
      ),
    );
  }
}

/// 發一篇 Threads（純文字）。
Future<void> showJobRadarCompose(BuildContext context) =>
    _sheet(context, const _ComposeSheet());

class _ComposeSheet extends ConsumerStatefulWidget {
  const _ComposeSheet();

  @override
  ConsumerState<_ComposeSheet> createState() => _ComposeSheetState();
}

class _ComposeSheetState extends ConsumerState<_ComposeSheet> {
  final _ctl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    final text = _ctl.text.trim();
    if (text.isEmpty) return;
    final token = await ref.read(jobRadarRepositoryProvider).threadsToken();
    if (!mounted) return;
    if (token.isEmpty) {
      await showAppNotice(context, '先到金鑰設定填 Threads token', isError: true);
      return;
    }
    final ok = await showAppConfirmDialog(
      context,
      title: '發佈到 Threads？',
      message: '發出去所有人都看得到',
      confirmLabel: '發佈',
      destructive: false,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(jobRadarServiceProvider).publishThreads(token, text);
      if (!mounted) return;
      Navigator.pop(context);
      await showAppNotice(context, '已發佈到 Threads');
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      await showAppNotice(context, '$e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Gap.screenSide,
        Gap.md,
        Gap.screenSide,
        Gap.xl + inset,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '發一篇 Threads',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: Gap.md),
          TextField(
            controller: _ctl,
            minLines: 5,
            maxLines: 12,
            maxLength: threadsMaxChars,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: '例如：接案中｜Flutter App、網站，作品集私訊',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: Gap.sm),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.radarAccent,
              foregroundColor: AppColors.radarAccentInk,
            ),
            onPressed: _busy || _ctl.text.trim().isEmpty ? null : _publish,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text(_busy ? '發佈中…' : '發佈'),
          ),
        ],
      ),
    );
  }
}

class _H extends StatelessWidget {
  const _H(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.sm),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.xs),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12, color: AppColors.ink3),
    ),
  );
}

class _Field extends StatelessWidget {
  const _Field({required this.ctl, required this.label, this.secret = false});

  final TextEditingController ctl;
  final String label;
  final bool secret;

  @override
  Widget build(BuildContext context) => TextField(
    controller: ctl,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: false,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      isDense: true,
    ),
  );
}
