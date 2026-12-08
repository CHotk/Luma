import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../app/theme/colors.dart';
import '../../app/theme/spacing.dart';
import '../../app/theme/typography.dart';
import '../../domain/book_dates.dart';
import '../../domain/models/book.dart';

/// 沒有封面圖時的書名色塊顏色：照書名挑，同一本書每次都一樣。
Color bookColor(Book b) {
  final sum = b.title.codeUnits.fold<int>(0, (s, c) => s + c);
  return AppColors.bookPalette[sum % AppColors.bookPalette.length];
}

final _decoded = <String, Uint8List>{};

/// 書的封面：有自己拍的用自己拍的，再來是搜尋帶進來的網址，都沒有（或載不出來）
/// 就是書名色塊。寬高比固定 2:3，外面包 [SizedBox] 決定寬度。
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.book,
    this.showTitle = true,
    this.radius = 4,
    this.shadow = true,
  });

  final Book book;
  final bool showTitle;
  final double radius;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final b64 = book.coverBase64;
    Widget? image;
    if (b64 != null && b64.isNotEmpty) {
      final bytes = _decoded.putIfAbsent(
        '${book.id}:${b64.length}',
        () => base64Decode(b64),
      );
      image = Image.memory(
        bytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    } else if (book.coverUrl != null && book.coverUrl!.isNotEmpty) {
      image = Image.network(
        book.coverUrl!,
        fit: BoxFit.cover,
        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return AspectRatio(
      aspectRatio: 2 / 3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: shadow
              ? const [
                  BoxShadow(
                    color: AppColors.bookShadow,
                    blurRadius: 10,
                    offset: Offset(0, 5),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: bookColor(book),
                child: showTitle
                    ? Padding(
                        padding: const EdgeInsets.all(6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              book.title,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                height: 1.25,
                                fontWeight: FontWeight.w800,
                                color: AppColors.ink,
                              ),
                            ),
                            Text(
                              book.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 8.5,
                                color: AppColors.ink2,
                              ),
                            ),
                          ],
                        ),
                      )
                    : null,
              ),
              ?image,
              // 左邊一道書背陰影，看起來像一本書不是一張卡片。
              const Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppColors.bookSpineDark,
                        AppColors.bookSpineLight,
                        AppColors.bookSpineClear,
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 星星：[onTap] 給了就能點（點第 n 顆＝n 星，再點同一顆取消）。
class BookStars extends StatelessWidget {
  const BookStars({
    super.key,
    required this.rating,
    this.onTap,
    this.size = 14,
  });

  final int rating;
  final ValueChanged<int>? onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 1; i <= 5; i++)
        GestureDetector(
          onTap: onTap == null ? null : () => onTap!(i == rating ? 0 : i),
          child: Padding(
            padding: EdgeInsets.only(right: size / 8),
            child: Icon(
              i <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
              size: size,
              color: i <= rating ? AppColors.mid : AppColors.ink3,
            ),
          ),
        ),
    ],
  );
}

/// 一個日期欄：上面三選一（日期／大概年份／不記得），下面依選的那種填
/// （2026-12-08 使用者要求起訖都要能填未知，以前的書才記得進來）。
class BookDateField extends StatelessWidget {
  const BookDateField({
    super.key,
    required this.label,
    required this.value,
    required this.today,
    required this.onChanged,
    this.firstDate,
  });

  final String label;
  final String? value;
  final DateTime today;
  final ValueChanged<String> onChanged;

  /// 日期選擇器最早能選到哪天（讀完不會早於開始），null＝1950。
  final String? firstDate;

  @override
  Widget build(BuildContext context) {
    final mode = bookDateMode(value);
    Widget body;
    switch (mode) {
      case BookDateMode.date:
        body = OutlinedButton.icon(
          onPressed: () async {
            final init = isFullDate(value) ? parseBookDate(value!) : today;
            final first = isFullDate(firstDate)
                ? parseBookDate(firstDate!)
                : DateTime(1950);
            final picked = await showDatePicker(
              context: context,
              initialDate: init.isBefore(first) ? first : init,
              firstDate: first,
              lastDate: today,
            );
            if (picked != null) onChanged(bookDateOf(picked));
          },
          icon: const Icon(Icons.event_rounded, size: 16),
          label: Text(
            isFullDate(value) ? bookDateLabel(value, thisYear: today.year) : '選日期',
          ),
        );
      case BookDateMode.year:
        final y = bookYearOf(value) ?? today.year;
        body = DropdownButton<int>(
          value: y,
          isExpanded: true,
          dropdownColor: AppColors.bookSheet,
          items: [
            for (var i = today.year; i >= 1950; i--)
              DropdownMenuItem(value: i, child: Text('約 $i 年')),
          ],
          onChanged: (v) => onChanged('$v'),
        );
      case BookDateMode.unknown:
        body = Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.glassEdge),
          ),
          child: Text('不記得', style: AppText.note),
        );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AppText.note),
        const SizedBox(height: Gap.xs),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final (m, l) in const [
              (BookDateMode.date, '日期'),
              (BookDateMode.year, '大概年份'),
              (BookDateMode.unknown, '不記得'),
            ])
              ChoiceChip(
                label: Text(l, style: const TextStyle(fontSize: 11)),
                selected: mode == m,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.zero,
                selectedColor: AppColors.bookAccent.withValues(alpha: 0.35),
                showCheckmark: false,
                onSelected: (_) {
                  if (mode != m) {
                    onChanged(switchBookDateMode(value, m, today));
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: Gap.xs),
        body,
      ],
    );
  }
}

/// 挑一張封面圖片回傳原始位元組；測試換成假的。
final bookCoverPickerProvider = Provider<Future<Uint8List?> Function()>(
  (ref) => () async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery);
    return f?.readAsBytes();
  },
);

/// 封面縮成寬 360 的 JPEG 再轉 base64：整份書單要同步到雲端，原圖太大。
/// 解不開（不是圖片）回 null。
String? shrinkCover(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    // 太短或壞掉的檔案，解碼器會直接丟錯，不是回 null。
    decoded = null;
  }
  if (decoded == null) return null;
  final small = decoded.width > 360
      ? img.copyResize(decoded, width: 360)
      : decoded;
  return base64Encode(img.encodeJpg(small, quality: 78));
}

/// 區塊標題：粗體字＋右邊灰色數量＋最右邊可點的小字。
class BookSectionTitle extends StatelessWidget {
  const BookSectionTitle(
    this.title, {
    super.key,
    this.count,
    this.action,
    this.onAction,
  });

  final String title;
  final int? count;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.lg, bottom: Gap.sm),
    child: Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 6),
          Text('$count', style: AppText.note),
        ],
        const Spacer(),
        if (action != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: AppColors.bookAccent,
            ),
            child: Text(action!, style: const TextStyle(fontSize: 12)),
          ),
      ],
    ),
  );
}

/// 空的時候的虛線框提示。
class BookEmpty extends StatelessWidget {
  const BookEmpty(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.glassEdge),
    ),
    child: Text(text, style: AppText.note, textAlign: TextAlign.center),
  );
}

/// 五個分頁共用的動作：點一本書看詳情、加一本（指定狀態）、快速切狀態。
class BookActions {
  const BookActions({
    required this.open,
    required this.add,
    required this.quick,
  });

  final void Function(Book book) open;
  final void Function(BookStatus status) add;
  final void Function(Book book, BookStatus status) quick;
}
