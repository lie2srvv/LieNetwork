import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/donators.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

class _DonorsAdapter implements HttpClientAdapter {
  _DonorsAdapter(this.donors);

  final List<Map<String, Object>> donors;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({'donors': donors}),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets('only the top three donors are shown', (tester) async {
    final donors = [
      for (var rank = 1; rank <= 10; rank++)
        {
          'rank': rank,
          'name': '@donor$rank',
          'amount': 1000 - rank * 50,
          'avatar': '/avatar/donor$rank.jpg',
        },
    ];
    final previous = request.dio.httpClientAdapter;
    request.dio.httpClientAdapter = _DonorsAdapter(donors);
    addTearDown(() => request.dio.httpClientAdapter = previous);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    globalState.container = container;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: DonatorsView()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('@donor1'), findsOneWidget);
    expect(find.text('@donor2'), findsOneWidget);
    expect(find.text('@donor3'), findsOneWidget);
    expect(find.text('@donor4'), findsNothing);
    expect(find.text('@donor10'), findsNothing);
  });
}
