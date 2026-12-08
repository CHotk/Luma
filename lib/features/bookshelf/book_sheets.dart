import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/colors.dart';
import '../../app/theme/spacing.dart';
import '../../app/theme/typography.dart';
import '../../data/repositories/book_repository.dart';
import '../../data/services/book_search_service.dart';
import '../../domain/book_dates.dart';
import '../../domain/models/book.dart';
import '../../shared/widgets/app_confirm_dialog.dart';
import '../../shared/widgets/app_notice.dart';
import 'book_widgets.dart';

Future<void> _sheet(BuildContext context, Widget child) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.bookSheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => child,
    );

/// 一本書的詳情：改狀態、開始／讀完日期（三種寫法）、評分、進度、心得、封面、
/// 書名作者，每改一下就存。五個分頁點書都開這個。
Future<void> showBookDetail(
  BuildContext context,
  Book book, {
  required VoidCallback onChanged,
}) => _sheet(context, BookDetailSheet(book: book, onChanged: onChanged));

/// 新增一本書：先搜尋（自動帶封面），找不到就手動打書名。
Future<void> showBookAdd(
  BuildContext context, {
  BookStatus status = BookStatus.want,
  required VoidCallback onChanged,
}) => _sheet(context, BookAddSheet(status: status, onChanged: onChanged));

class BookDetailSheet extends ConsumerStatefulWidget {
  const BookDetailSheet({
    super.key,
    required this.book,
    required this.onChanged,
  });

  final Book book;
  final VoidCallback onChanged;

  @override
  ConsumerState<BookDetailSheet> createState() => _BookDetailSheetState();
}

class _BookDetailSheetState extends ConsumerState<BookDetailSheet> {
  late Book _b = widget.book;
  late final _note = TextEditingController(text: widget.book.note ?? '');
  Timer? _noteSave;

  @override
  void dispose() {
    // 心得打到一半就關掉也要存。
    if (_noteSave?.isActive ?? false) {
      _noteSave!.cancel();
      unawaited(_save(_b));
    }
    _note.dispose();
    super.dispose();
  }

  /// 先拿好：關掉面板（dispose）時還要存沒存完的心得，那時已經不能用 ref。
  late final BookRepository _repo = ref.read(bookRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _repo;
  }

  Future<void> _save(Book b) async {
    await _repo.save(b);
    widget.onChanged();
  }

  void _set(Book b) {
    setState(() => _b = b);
    unawaited(_save(b));
  }

  Future<void> _delete() async {
    final ok = await showAppConfirmDialog(
      context,
      title: '從書櫃移除《${_b.title}》？',
      confirmLabel: '移除',
    );
    if (!ok) return;
    await ref.read(bookRepositoryProvider).delete(_b.id);
    widget.onChanged();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _pickCover() async {
    final bytes = await ref.read(bookCoverPickerProvider)();
    if (bytes == null) return;
    final b64 = shrinkCover(bytes);
    if (!mounted) return;
    if (b64 == null) {
      showAppNotice(context, '這個檔案不是圖片');
      return;
    }
    _set(_b.copyWith(coverBase64: b64));
  }

  Future<void> _editInfo() async {
    final r = await showDialog<(String, String, int?)>(
      context: context,
      builder: (_) => _InfoDialog(book: _b),
    );
    if (r == null) return;
    _set(_b.copyWith(title: r.$1, author: r.$2, pages: r.$3));
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final b = _b;
    final days = bookDays(b, today);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('完成'),
              ),
              Expanded(
                child: Text(
                  b.status.label,
                  textAlign: TextAlign.center,
                  style: AppText.label,
                ),
              ),
              TextButton(
                onPressed: _delete,
                style: TextButton.styleFrom(foregroundColor: AppColors.bad),
                child: const Text('移除'),
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(width: 104, child: BookCover(book: b)),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      b.title,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                      ),
                    ),
                    if (b.author.isNotEmpty)
                      Text(b.author, style: AppText.bodyDim),
                    if (b.pages != null)
                      Text('${b.pages} 頁', style: AppText.note),
                    TextButton.icon(
                      onPressed: _editInfo,
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: const Text('改書名／作者'),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    if (b.status == BookStatus.done)
                      BookStars(
                        rating: b.rating,
                        size: 24,
                        onTap: (r) => _set(b.copyWith(rating: r)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.md),
          SegmentedButton<BookStatus>(
            segments: [
              for (final s in BookStatus.values)
                ButtonSegment(value: s, label: Text(s.label)),
            ],
            selected: {b.status},
            showSelectedIcon: false,
            onSelectionChanged: (s) => _set(applyBookStatus(b, s.first, today)),
          ),
          const SizedBox(height: Gap.xs),
          Text(
            '切到「閱讀中」會記今天開始；切到「已讀」會記今天讀完。日期都能再改，'
            '以前的書可以選「大概年份」或「不記得」。',
            style: AppText.note,
          ),
          if (b.status != BookStatus.want) ...[
            const SizedBox(height: Gap.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: BookDateField(
                    label: '開始讀',
                    value: b.start,
                    today: today,
                    onChanged: (v) =>
                        _set(setBookDate(b, isStart: true, value: v)),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: b.status == BookStatus.done
                      ? BookDateField(
                          label: '讀完',
                          value: b.end,
                          today: today,
                          firstDate: b.start,
                          onChanged: (v) =>
                              _set(setBookDate(b, isStart: false, value: v)),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('讀完', style: AppText.note),
                            const SizedBox(height: 40),
                            Text(
                              '還在讀',
                              textAlign: TextAlign.center,
                              style: AppText.note,
                            ),
                          ],
                        ),
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            _DurationBox(book: b, days: days, today: today),
          ],
          if (b.status == BookStatus.reading) ...[
            const SizedBox(height: Gap.md),
            Text('進度 ${b.progress}%', style: AppText.note),
            Slider(
              value: b.progress.toDouble(),
              max: 100,
              divisions: 20,
              activeColor: AppColors.bookAccent,
              label: '${b.progress}%',
              onChanged: (v) =>
                  setState(() => _b = b.copyWith(progress: v.round())),
              onChangeEnd: (v) => _set(_b.copyWith(progress: v.round())),
            ),
            FilledButton.icon(
              onPressed: () => _set(applyBookStatus(b, BookStatus.done, today)),
              icon: const Icon(Icons.check_rounded),
              label: Text('讀完了（記今天 ${today.month}/${today.day}）'),
            ),
          ],
          if (b.status == BookStatus.want) ...[
            const SizedBox(height: Gap.md),
            FilledButton.icon(
              onPressed: () =>
                  _set(applyBookStatus(b, BookStatus.reading, today)),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('今天開始讀'),
            ),
          ],
          const SizedBox(height: Gap.md),
          TextField(
            controller: _note,
            minLines: 2,
            maxLines: 6,
            decoration: const InputDecoration(
              labelText: '心得・摘句',
              hintText: '寫一句話也好',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) {
              _b = _b.copyWith(note: v.trim().isEmpty ? null : v);
              _noteSave?.cancel();
              _noteSave = Timer(
                const Duration(milliseconds: 600),
                () => unawaited(_save(_b)),
              );
            },
          ),
          const SizedBox(height: Gap.md),
          OutlinedButton.icon(
            onPressed: _pickCover,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('換封面（拍照或選圖片）'),
          ),
          if (b.coverBase64 != null)
            TextButton(
              onPressed: () => _set(b.copyWith(coverBase64: null)),
              child: Text(b.coverUrl == null ? '拿掉自己的封面' : '改回搜尋到的封面'),
            ),
        ],
      ),
    );
  }
}

class _DurationBox extends StatelessWidget {
  const _DurationBox({
    required this.book,
    required this.days,
    required this.today,
  });

  final Book book;
  final int? days;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final b = book;
    final y = today.year;
    String text;
    String? sub;
    if (days != null) {
      if (b.status == BookStatus.done) {
        text =
            '從 ${bookDateLabel(b.start, thisYear: y)} 到 '
            '${bookDateLabel(b.end, thisYear: y)}，共 $days 天';
        if (b.pages != null && days! > 0) {
          sub = '平均一天 ${(b.pages! / days!).round()} 頁';
        }
      } else {
        text = '已經讀了 $days 天';
      }
    } else {
      text =
          '${bookDateLabel(b.start, thisYear: y)} – '
          '${b.status == BookStatus.done ? bookDateLabel(b.end, thisYear: y) : '還在讀'}';
      final yr = bookYearOf(b.end);
      sub =
          '日期不完整，不算天數；平均幾天、最快讀完會跳過這本'
          '${b.status == BookStatus.done ? '，讀完的本數照算${yr == null ? '' : '（算在 $yr 年）'}' : ''}。';
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.glassFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: AppText.body),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(sub, style: AppText.note),
          ],
        ],
      ),
    );
  }
}

class _InfoDialog extends StatefulWidget {
  const _InfoDialog({required this.book});
  final Book book;

  @override
  State<_InfoDialog> createState() => _InfoDialogState();
}

class _InfoDialogState extends State<_InfoDialog> {
  late final _t = TextEditingController(text: widget.book.title);
  late final _a = TextEditingController(text: widget.book.author);
  late final _p = TextEditingController(
    text: widget.book.pages?.toString() ?? '',
  );

  @override
  void dispose() {
    _t.dispose();
    _a.dispose();
    _p.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('書名／作者'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _t,
          decoration: const InputDecoration(labelText: '書名'),
        ),
        TextField(
          controller: _a,
          decoration: const InputDecoration(labelText: '作者'),
        ),
        TextField(
          controller: _p,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: '頁數（可不填）'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          final t = _t.text.trim();
          if (t.isEmpty) return;
          Navigator.of(
            context,
          ).pop((t, _a.text.trim(), int.tryParse(_p.text.trim())));
        },
        child: const Text('儲存'),
      ),
    ],
  );
}

// ── 新增 ──────────────────────────────────────────────────────

class BookAddSheet extends ConsumerStatefulWidget {
  const BookAddSheet({
    super.key,
    required this.status,
    required this.onChanged,
  });

  final BookStatus status;
  final VoidCallback onChanged;

  @override
  ConsumerState<BookAddSheet> createState() => _BookAddSheetState();
}

class _BookAddSheetState extends ConsumerState<BookAddSheet> {
  final _q = TextEditingController();
  List<BookSearchHit>? _hits;
  String? _error;
  bool _searching = false;
  int _searchSeq = 0;

  /// 選好一本之後（第二步）的草稿；null＝還在搜尋那一步。
  Book? _draft;
  late BookStatus _status = widget.status;
  final _title = TextEditingController();
  final _author = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    _title.dispose();
    _author.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    final seq = ++_searchSeq;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final hits = await ref.read(bookSearchServiceProvider).search(q);
      if (!mounted || seq != _searchSeq) return;
      setState(() => _hits = hits);
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _hits = const [];
        _error = e is BookSearchException ? e.message : '連不上搜尋，可以直接手動新增';
      });
    } finally {
      if (mounted && seq == _searchSeq) setState(() => _searching = false);
    }
  }

  void _pick({
    required String title,
    String author = '',
    int? pages,
    String? coverUrl,
  }) {
    final now = DateTime.now();
    _title.text = title;
    _author.text = author;
    setState(() {
      _draft = Book(
        id: BookRepository.newId(),
        title: title,
        author: author,
        pages: pages,
        coverUrl: coverUrl,
        addedAt: now,
      );
      _draft = _withStatus(_draft!, _status, now);
    });
  }

  /// 第二步切狀態：想讀沒有日期；閱讀中預設今天開始；已讀預設今天開始今天讀完，
  /// 已經填過的保留。
  Book _withStatus(Book d, BookStatus s, DateTime today) {
    final t = bookDateOf(today);
    return switch (s) {
      BookStatus.want => d.copyWith(status: s, start: null, end: null),
      BookStatus.reading => d.copyWith(
        status: s,
        start: d.start ?? t,
        end: null,
      ),
      BookStatus.done => d.copyWith(
        status: s,
        start: d.start ?? t,
        end: d.end ?? t,
      ),
    };
  }

  Future<void> _pickCover() async {
    final bytes = await ref.read(bookCoverPickerProvider)();
    if (bytes == null) return;
    final b64 = shrinkCover(bytes);
    if (!mounted) return;
    if (b64 == null) {
      showAppNotice(context, '這個檔案不是圖片');
      return;
    }
    setState(() => _draft = _draft!.copyWith(coverBase64: b64));
  }

  Future<void> _commit() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      showAppNotice(context, '書名不能空白');
      return;
    }
    final b = _draft!.copyWith(title: title, author: _author.text.trim());
    await ref.read(bookRepositoryProvider).save(b);
    widget.onChanged();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: _draft == null ? _searchStep() : _confirmStep(),
  );

  Widget _searchStep() {
    final q = _q.text.trim();
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        Text('新增一本書', style: AppText.title, textAlign: TextAlign.center),
        const SizedBox(height: Gap.md),
        TextField(
          controller: _q,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '書名、作者或 ISBN',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: '搜尋',
              onPressed: _search,
              icon: const Icon(Icons.search_rounded),
            ),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _search(),
        ),
        const SizedBox(height: Gap.xs),
        Text('搜尋會自動帶封面；找不到可以手動新增，再自己拍封面。', style: AppText.note),
        const SizedBox(height: Gap.sm),
        if (_searching)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(_error!, style: const TextStyle(color: AppColors.bad)),
          ),
        if (!_searching && _hits != null && _hits!.isEmpty && _error == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('找不到「$q」', style: AppText.note),
          ),
        for (final h in _hits ?? const <BookSearchHit>[])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SizedBox(
              width: 40,
              child: BookCover(
                book: Book(
                  id: 'hit',
                  title: h.title,
                  author: h.author,
                  coverUrl: h.coverUrl,
                  addedAt: DateTime(2000),
                ),
                showTitle: false,
                radius: 2,
              ),
            ),
            title: Text(h.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                h.author,
                if (h.pages != null) '${h.pages} 頁',
              ].where((s) => s.isNotEmpty).join('・'),
              style: AppText.note,
            ),
            trailing: const Icon(
              Icons.add_rounded,
              color: AppColors.bookAccent,
            ),
            onTap: () => _pick(
              title: h.title,
              author: h.author,
              pages: h.pages,
              coverUrl: h.coverUrl,
            ),
          ),
        if (q.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.edit_note_rounded),
            title: Text('手動新增「$q」'),
            subtitle: Text('沒有封面也沒關係，之後可以拍', style: AppText.note),
            onTap: () => _pick(title: q),
          ),
      ],
    );
  }

  Widget _confirmStep() {
    final d = _draft!;
    final today = DateTime.now();
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        Row(
          children: [
            TextButton(
              onPressed: () => setState(() => _draft = null),
              child: const Text('‹ 重選'),
            ),
            Expanded(
              child: Text(
                '加入書櫃',
                textAlign: TextAlign.center,
                style: AppText.label,
              ),
            ),
            TextButton(onPressed: _commit, child: const Text('加入')),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SizedBox(
              width: 96,
              child: BookCover(
                book: d.copyWith(title: _title.text, author: _author.text),
              ),
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(
                children: [
                  TextField(
                    controller: _title,
                    decoration: const InputDecoration(labelText: '書名'),
                    onChanged: (_) => setState(() {}),
                  ),
                  TextField(
                    controller: _author,
                    decoration: const InputDecoration(labelText: '作者'),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Gap.sm),
        OutlinedButton.icon(
          onPressed: _pickCover,
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(d.coverBase64 == null ? '拍封面／選圖片' : '換一張'),
        ),
        const SizedBox(height: Gap.md),
        SegmentedButton<BookStatus>(
          segments: [
            for (final s in BookStatus.values)
              ButtonSegment(value: s, label: Text(s.label)),
          ],
          selected: {_status},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() {
            _status = s.first;
            _draft = _withStatus(d, _status, today);
          }),
        ),
        if (_status != BookStatus.want) ...[
          const SizedBox(height: Gap.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: BookDateField(
                  label: '開始讀',
                  value: d.start,
                  today: today,
                  onChanged: (v) => setState(
                    () => _draft = setBookDate(d, isStart: true, value: v),
                  ),
                ),
              ),
              if (_status == BookStatus.done) ...[
                const SizedBox(width: Gap.md),
                Expanded(
                  child: BookDateField(
                    label: '讀完',
                    value: d.end,
                    today: today,
                    firstDate: d.start,
                    onChanged: (v) => setState(
                      () => _draft = setBookDate(d, isStart: false, value: v),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (_status == BookStatus.done) ...[
            const SizedBox(height: Gap.xs),
            Text('以前讀的記不得日期？選「大概年份」或「不記得」就好，之後想起來再補。', style: AppText.note),
          ],
        ],
        const SizedBox(height: Gap.md),
        FilledButton(onPressed: _commit, child: Text('加入「${_status.label}」')),
      ],
    );
  }
}
