/// 接案雷達（2026-12-10）：在 Threads 上搜關鍵字找接案貼文，找到新的推到
/// Telegram，使用者自己去留言。使用者說先做最小可行版、不用出五版設計稿。
library;

/// 要搜的關鍵字。刪除用墓碑，跟其他紀錄同一套多裝置同步規矩。
class JobKeyword {
  const JobKeyword({
    required this.id,
    required this.word,
    required this.addedAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String word;
  final DateTime addedAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  DateTime get syncedAt => updatedAt ?? addedAt;

  JobKeyword copyWith({DateTime? updatedAt, DateTime? deletedAt}) => JobKeyword(
    id: id,
    word: word,
    addedAt: addedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt ?? this.deletedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'word': word,
    'addedAt': addedAt.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
    'deletedAt': deletedAt?.toIso8601String(),
  };

  factory JobKeyword.fromJson(Map<String, dynamic> j) {
    DateTime? dt(String k) =>
        j[k] == null ? null : DateTime.parse(j[k] as String);
    return JobKeyword(
      id: j['id'] as String,
      word: j['word'] as String? ?? '',
      addedAt: dt('addedAt')!,
      updatedAt: dt('updatedAt'),
      deletedAt: dt('deletedAt'),
    );
  }
}

/// 找到的貼文處理到哪：新的、已留言、略過。
enum JobHitStatus { fresh, replied, skipped }

/// 搜到的一篇貼文。id 用 Threads 貼文 id，同一篇不會重複出現、重複通知。
/// 找到過的一筆都不刪（紀錄類資料不刪），略過只是不顯示在「新的」。
class JobHit {
  const JobHit({
    required this.id,
    required this.keyword,
    required this.text,
    required this.username,
    required this.permalink,
    required this.foundAt,
    this.postedAt,
    this.status = JobHitStatus.fresh,
    this.notified = false,
    this.updatedAt,
  });

  final String id;

  /// 用哪個關鍵字搜到的（第一次搜到那個）。
  final String keyword;
  final String text;
  final String username;
  final String permalink;
  final DateTime? postedAt;
  final DateTime foundAt;
  final JobHitStatus status;

  /// 推過 Telegram 了沒（多台裝置開著也不會重複推）。
  final bool notified;
  final DateTime? updatedAt;

  DateTime get syncedAt => updatedAt ?? foundAt;

  JobHit copyWith({
    JobHitStatus? status,
    bool? notified,
    DateTime? updatedAt,
  }) => JobHit(
    id: id,
    keyword: keyword,
    text: text,
    username: username,
    permalink: permalink,
    postedAt: postedAt,
    foundAt: foundAt,
    status: status ?? this.status,
    notified: notified ?? this.notified,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'keyword': keyword,
    'text': text,
    'username': username,
    'permalink': permalink,
    'postedAt': postedAt?.toIso8601String(),
    'foundAt': foundAt.toIso8601String(),
    'status': status.name,
    'notified': notified,
    'updatedAt': updatedAt?.toIso8601String(),
  };

  factory JobHit.fromJson(Map<String, dynamic> j) {
    DateTime? dt(String k) =>
        j[k] == null ? null : DateTime.tryParse(j[k] as String);
    return JobHit(
      id: j['id'] as String,
      keyword: j['keyword'] as String? ?? '',
      text: j['text'] as String? ?? '',
      username: j['username'] as String? ?? '',
      permalink: j['permalink'] as String? ?? '',
      postedAt: dt('postedAt'),
      foundAt: dt('foundAt')!,
      status: JobHitStatus.values.firstWhere(
        (s) => s.name == j['status'],
        orElse: () => JobHitStatus.fresh,
      ),
      notified: j['notified'] as bool? ?? false,
      updatedAt: dt('updatedAt'),
    );
  }
}

/// 推到 Telegram 的那則訊息內文（純文字，不用 parse_mode，貼文裡有特殊
/// 符號也不會壞）。內文太長截斷，按鈕另外帶連結。
String jobHitTelegramText(JobHit h) {
  // 用 runes 截，emoji 不會被切成半個。
  final runes = h.text.runes;
  final body = runes.length > 300
      ? '${String.fromCharCodes(runes.take(300))}…'
      : h.text;
  return '🔎 接案雷達｜關鍵字「${h.keyword}」\n'
      '@${h.username}\n\n'
      '$body';
}
