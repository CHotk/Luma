import 'dart:convert';

import 'package:http/http.dart' as http;

/// 搜尋到的一本書：書名、作者、頁數、封面網址。
typedef BookSearchHit = ({
  String title,
  String author,
  int? pages,
  String? coverUrl,
});

/// 新增書時用書名、作者或 ISBN 搜尋，自動帶封面（2026-12-08）。
///
/// 用 Google Books：不用金鑰、網頁版可以直接跨站呼叫、中文書也找得到。
/// 找不到或連不上就回空清單，畫面會讓使用者手動新增、自己拍封面。
class BookSearchService {
  BookSearchService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<List<BookSearchHit>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final uri = Uri.https('www.googleapis.com', '/books/v1/volumes', {
      'q': q,
      'maxResults': '12',
      'printType': 'books',
    });
    final res = await _client.get(uri);
    if (res.statusCode != 200) {
      throw BookSearchException('搜尋失敗（${res.statusCode}）');
    }
    final items =
        (jsonDecode(utf8.decode(res.bodyBytes))
                as Map<String, dynamic>)['items']
            as List? ??
        const [];
    return [
      for (final it in items.cast<Map<String, dynamic>>())
        if (it['volumeInfo'] case final Map<String, dynamic> v
            when (v['title'] as String?)?.isNotEmpty ?? false)
          (
            title: [
              v['title'] as String,
              if ((v['subtitle'] as String?)?.isNotEmpty ?? false)
                v['subtitle'] as String,
            ].join('：'),
            author: ((v['authors'] as List?) ?? const []).join('、'),
            pages: (v['pageCount'] as num?)?.toInt(),
            coverUrl: _cover(v['imageLinks']),
          ),
    ];
  }

  /// Google 給的封面網址是 http，網頁版要 https 才載得出來。
  static String? _cover(Object? links) {
    if (links is! Map) return null;
    final url = (links['thumbnail'] ?? links['smallThumbnail']) as String?;
    if (url == null) return null;
    return url.replaceFirst('http://', 'https://').replaceAll('&edge=curl', '');
  }
}

class BookSearchException implements Exception {
  BookSearchException(this.message);
  final String message;
  @override
  String toString() => message;
}
