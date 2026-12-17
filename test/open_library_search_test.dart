import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openlib/core/book_language.dart';
import 'package:openlib/services/open_library_search.dart';
import 'package:openlib/services/search_manager.dart';

class _Catalogue implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int status = 200;
  Object body = {'docs': []};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const source = SearchProviderId.openLibrary;
  const query = SearchQuery(text: 'Les Misérables', source: source);
  late OpenLibrarySearch provider;
  late _Catalogue catalogue;

  setUp(() {
    catalogue = _Catalogue();
    provider = OpenLibrarySearch(dio: Dio()..httpClientAdapter = catalogue);
  });

  test('requires an explicit selection and a non-empty search', () async {
    expect(provider.id, source);
    expect(provider.displayName, 'Open Library');
    expect(await provider.search(const SearchQuery(text: 'Hugo')), isEmpty);
    expect(await provider.search(const SearchQuery(text: '  ', source: source)),
        isEmpty);
    expect(catalogue.requests, isEmpty);
  });

  test('one request supplies the work link, authors and cover URL', () async {
    catalogue.body = {
      'docs': [
        {
          'key': '/works/OL1063588W',
          'title': 'Les Misérables',
          'author_name': ['Victor Hugo', '', null],
          'first_publish_year': 1862,
          'cover_i': 12721865,
        },
        {'key': 'OL123W', 'title': 'Cosette', 'cover_i': -1},
      ],
    };
    final books = await provider.search(query);
    final request = catalogue.requests.single;
    expect(request.uri.origin, 'https://openlibrary.org');
    expect(request.uri.path, '/search.json');
    expect(request.uri.queryParameters['q'], 'Les Misérables');
    expect(request.uri.queryParameters['page'], '1');
    expect(request.uri.queryParameters['limit'], '20');
    expect(request.headers['User-Agent'],
        contains('https://github.com/Mystlife/OpenlibExtended'));
    expect(request.connectTimeout, isNotNull);
    expect(request.receiveTimeout, isNotNull);
    expect(request.followRedirects, isFalse);

    expect(books, hasLength(2));
    expect(books.first.title, 'Les Misérables');
    expect(books.first.author, 'Victor Hugo');
    expect(books.first.info, '1862');
    expect(books.first.link, 'https://openlibrary.org/works/OL1063588W');
    expect(books.first.thumbnail,
        'https://covers.openlibrary.org/b/id/12721865-M.jpg?default=false');
    expect(books.last.link, 'https://openlibrary.org/works/OL123W');
    expect(books.last.md5, isNot(books.first.md5));
    expect(books.last.thumbnail, isNull);
    expect(books.last.author, isNull);
  });

  test('only accepts work IDs and numeric cover IDs', () async {
    catalogue.body = {
      'docs': [
        null,
        {'key': 'OL1W', 'title': ' '},
        for (final key in [
          'https://other.invalid/works/OL1W',
          '//other.invalid/works/OL1W',
          '/works/OL1W/../../other',
          '/works/OL1W?url=other',
          '/books/OL1M',
          'OL1W#details',
        ])
          {'key': key, 'title': 'Invalid'},
        {'key': 'OL2W', 'title': 'Valid', 'cover_i': 'https://other.invalid/'},
      ],
    };
    final book = (await provider.search(query)).single;
    expect(book.link, 'https://openlibrary.org/works/OL2W');
    expect(book.thumbnail, isNull);
  });

  test('combines advanced fields, language, date range and pagination',
      () async {
    catalogue.body = {
      'docs': [
        {'key': 'OL1W', 'title': 'Poems'},
      ],
    };
    final books = await provider.search(const SearchQuery(
      source: source,
      text: '',
      filtersEnabled: true,
      author: 'Victor Hugo',
      publisher: 'A & B',
      year: '2010-2014',
      language: 'fr',
      sort: 'oldest',
      page: 2,
    ));
    final params = catalogue.requests.single.uri.queryParameters;
    expect(params['q'],
        'author:"Victor Hugo" publisher:"A & B" publish_year:[2010 TO 2014] language:fre');
    expect(params['page'], '2');
    expect(params['sort'], 'old');
    expect(bookLanguageName(books.single.info), 'French');
  });

  test('maps the other date choices and omits disabled filters', () async {
    for (final year in ['Before 1980', '2020']) {
      await provider.search(SearchQuery(
        source: source,
        text: 'Hugo',
        filtersEnabled: true,
        year: year,
      ));
    }
    await provider.search(const SearchQuery(
      source: source,
      text: 'Hugo',
      language: 'fr',
      year: '2021',
      author: 'x',
    ));
    expect(catalogue.requests.map((r) => r.uri.queryParameters['q']), [
      'Hugo publish_year:[* TO 1979]',
      'Hugo publish_year:2020',
      'Hugo',
    ]);
  });

  test('distinguishes no matches from malformed data and outages', () async {
    expect(await provider.search(query), isEmpty);
    catalogue.body = {'error': 'Invalid query'};
    await expectLater(provider.search(query), throwsFormatException);
    catalogue.status = 503;
    await expectLater(provider.search(query), throwsA(isA<DioException>()));
  });
}
