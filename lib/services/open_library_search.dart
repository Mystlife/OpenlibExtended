import 'package:dio/dio.dart';

import 'package:openlib/core/book_language.dart';
import 'package:openlib/services/annas_archieve.dart' show BookData;
import 'package:openlib/services/search_manager.dart';

/// Open Library lists works, each of which can have many editions.
/// A result opens the work's catalogue page and carries no file URL.
class OpenLibrarySearch implements SearchProvider {
  OpenLibrarySearch({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  @override
  SearchProviderId get id => SearchProviderId.openLibrary;

  @override
  String get displayName => 'Open Library';

  @override
  Future<List<BookData>> search(SearchQuery query) async {
    if (query.source != id || query.isEmpty) return const [];

    final terms = [if (query.text.trim().isNotEmpty) query.text.trim()];
    String? language;
    String? sort;
    if (query.filtersEnabled) {
      final author = query.author.trim();
      final publisher = query.publisher.trim();
      if (author.isNotEmpty) terms.add('author:${_quote(author)}');
      if (publisher.isNotEmpty) terms.add('publisher:${_quote(publisher)}');

      final year = _yearFilter(query.year.trim());
      if (year != null) terms.add('publish_year:$year');
      // 'lang=fr' only boosts French editions. 'language:fre' requires one.
      language = bookLanguageName(query.language);
      final code = _languages[language];
      if (code != null) terms.add('language:$code');
      if (query.sort == 'newest') sort = 'new';
      if (query.sort == 'oldest') sort = 'old';
    }
    if (terms.isEmpty) return const [];

    final response = await _dio.get<Object>(
      'https://openlibrary.org/search.json',
      queryParameters: {
        'q': terms.join(' '),
        'fields': 'key,title,author_name,first_publish_year,cover_i',
        'limit': 20,
        'page': query.page < 1 ? 1 : query.page,
        if (sort != null) 'sort': sort,
      },
      options: Options(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 20),
        followRedirects: false,
        headers: const {
          'Accept': 'application/json',
          'User-Agent':
              'OpenlibExtended (https://github.com/Mystlife/OpenlibExtended)',
        },
      ),
    );
    final data = response.data;
    if (data is! Map || data['docs'] is! List) {
      throw const FormatException('Invalid Open Library search response');
    }
    return (data['docs'] as List)
        .whereType<Map>()
        .map((doc) => _book(doc, language))
        .whereType<BookData>()
        .toList();
  }

  // The documented API example uses bare IDs, live responses use /works/IDs.
  static final _workKey = RegExp(r'^(?:/works/)?(OL[0-9]+W)$');

  BookData? _book(Map doc, String? language) {
    final key = doc['key'];
    final title = doc['title'];
    if (key is! String || title is! String || title.trim().isEmpty) return null;
    final workId = _workKey.firstMatch(key)?.group(1);
    if (workId == null) return null;

    final names = doc['author_name'];
    final authors = names is List
        ? names
            .whereType<String>()
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .join(', ')
        : '';
    final cover = doc['cover_i'];
    final year = doc['first_publish_year'];
    final info = [
      if (language != null) language,
      if (year is int) year.toString(),
    ].join(', ');

    return BookData(
      title: title.trim(),
      author: authors.isEmpty ? null : authors,
      thumbnail: cover is int && cover > 0
          ? 'https://covers.openlibrary.org/b/id/$cover-M.jpg?default=false'
          : null,
      link: 'https://openlibrary.org/works/$workId',
      md5: workId,
      info: info.isEmpty ? null : info,
    );
  }

  static String _quote(String value) =>
      '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  static String? _yearFilter(String year) {
    if (RegExp(r'^\d{4}$').hasMatch(year)) return year;
    if (year == 'Before 1980') return '[* TO 1979]';
    final range = RegExp(r'^(\d{4})-(\d{4})$').firstMatch(year);
    return range == null ? null : '[${range[1]} TO ${range[2]}]';
  }

  // Open Library indexes languages by MARC code.
  static const _languages = {
    'English': 'eng',
    'Spanish': 'spa',
    'French': 'fre',
    'German': 'ger',
    'Italian': 'ita',
    'Portuguese': 'por',
    'Russian': 'rus',
    'Chinese': 'chi',
    'Japanese': 'jpn',
    'Korean': 'kor',
    'Arabic': 'ara',
    'Hindi': 'hin',
    'Malayalam': 'mal',
    'Dutch': 'dut',
    'Polish': 'pol',
    'Turkish': 'tur',
    'Swedish': 'swe',
    'Indonesian': 'ind',
    'Vietnamese': 'vie',
    'Czech': 'cze',
    'Greek': 'gre',
    'Romanian': 'rum',
    'Hungarian': 'hun',
    'Ukrainian': 'ukr',
    'Hebrew': 'heb',
    'Thai': 'tha',
    'Persian': 'per',
    'Bengali': 'ben',
    'Finnish': 'fin',
    'Norwegian': 'nor',
    'Danish': 'dan',
  };
}
