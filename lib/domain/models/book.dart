/// 書櫃裡的一本書（2026-12-08 使用者要求：記想讀、讀過的書、開始讀跟讀完的
/// 日期，要有封面像電子書櫃）。設計稿五版
/// `design-history/書櫃功能設計/2026-12-08_書櫃功能五種設計.html` 使用者要
/// 全部做成分頁，所以五個分頁都讀這同一份資料，不各存一份。
///
/// 日期（[start]、[end]）是字串，不是 DateTime，因為使用者要求「起訖時間都要
/// 可以填未知，這樣以前的書才能紀錄」，所以一個日期有三種寫法：
/// - `'2026-03-14'`：確切日期
/// - `'2019'`：只記得大概哪一年
/// - `'?'`：不記得
///
/// `null` 代表「還沒有」（想讀的書沒有開始日、還在讀的書沒有讀完日），跟「不記
/// 得」不一樣。判斷跟顯示一律走 `domain/book_dates.dart`，不要在畫面裡自己拆字串。
///
/// 刪除用墓碑（[deletedAt]），跟其他紀錄同一套多裝置同步規矩。
enum BookStatus {
  want('想讀'),
  reading('閱讀中'),
  done('已讀');

  const BookStatus(this.label);
  final String label;
}

class Book {
  const Book({
    required this.id,
    required this.title,
    this.author = '',
    this.status = BookStatus.want,
    this.start,
    this.end,
    this.rating = 0,
    this.progress = 0,
    this.pages,
    this.note,
    this.coverUrl,
    this.coverBase64,
    required this.addedAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String title;
  final String author;
  final BookStatus status;

  /// 開始讀的日期（三種寫法見類別說明）。
  final String? start;

  /// 讀完的日期（三種寫法見類別說明）。
  final String? end;

  /// 0＝還沒評分，1～5 顆星。
  final int rating;

  /// 閱讀中的進度百分比 0～100。
  final int progress;
  final int? pages;

  /// 心得、摘句。
  final String? note;

  /// 搜尋自動帶進來的封面網址。
  final String? coverUrl;

  /// 自己拍或選的封面（縮小過的 JPEG），有的話優先用這張。
  final String? coverBase64;

  final DateTime addedAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  DateTime get syncedAt => updatedAt ?? addedAt;

  static const _keep = Object();

  Book copyWith({
    String? title,
    String? author,
    BookStatus? status,
    Object? start = _keep,
    Object? end = _keep,
    int? rating,
    int? progress,
    Object? pages = _keep,
    Object? note = _keep,
    Object? coverUrl = _keep,
    Object? coverBase64 = _keep,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) => Book(
    id: id,
    title: title ?? this.title,
    author: author ?? this.author,
    status: status ?? this.status,
    start: identical(start, _keep) ? this.start : start as String?,
    end: identical(end, _keep) ? this.end : end as String?,
    rating: rating ?? this.rating,
    progress: progress ?? this.progress,
    pages: identical(pages, _keep) ? this.pages : pages as int?,
    note: identical(note, _keep) ? this.note : note as String?,
    coverUrl: identical(coverUrl, _keep) ? this.coverUrl : coverUrl as String?,
    coverBase64: identical(coverBase64, _keep)
        ? this.coverBase64
        : coverBase64 as String?,
    addedAt: addedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt ?? this.deletedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'author': author,
    'status': status.name,
    'start': start,
    'end': end,
    'rating': rating,
    'progress': progress,
    'pages': pages,
    'note': note,
    'coverUrl': coverUrl,
    'coverBase64': coverBase64,
    'addedAt': addedAt.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
    'deletedAt': deletedAt?.toIso8601String(),
  };

  factory Book.fromJson(Map<String, dynamic> j) {
    DateTime? dt(String k) =>
        j[k] == null ? null : DateTime.parse(j[k] as String);
    return Book(
      id: j['id'] as String,
      title: j['title'] as String? ?? '',
      author: j['author'] as String? ?? '',
      status: BookStatus.values.firstWhere(
        (s) => s.name == j['status'],
        orElse: () => BookStatus.want,
      ),
      start: j['start'] as String?,
      end: j['end'] as String?,
      rating: (j['rating'] as num?)?.toInt() ?? 0,
      progress: (j['progress'] as num?)?.toInt() ?? 0,
      pages: (j['pages'] as num?)?.toInt(),
      note: j['note'] as String?,
      coverUrl: j['coverUrl'] as String?,
      coverBase64: j['coverBase64'] as String?,
      addedAt: dt('addedAt')!,
      updatedAt: dt('updatedAt'),
      deletedAt: dt('deletedAt'),
    );
  }
}
