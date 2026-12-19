import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:travelguard/core/api.dart';
import 'package:travelguard/core/models.dart';
import 'package:travelguard/main.dart';

class MemoryStore implements KeyStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    data.remove(key);
  }
}

ApiClient client(MemoryStore store,
        Future<http.Response> Function(http.Request) handler) =>
    ApiClient(
        baseUrl: 'http://test', store: store, client: MockClient(handler));

void main() {
  test('time and date formatting', () {
    expect(hhmm(605), '10:05');
    expect(isoDate(DateTime(2026, 1, 5)), '2026-01-05');
  });

  test('expired token is refreshed once for parallel requests', () async {
    final store = MemoryStore()
      ..data.addAll({'access': 'old', 'refresh': 'r1'});
    var refreshes = 0;
    final api = client(store, (request) async {
      if (request.url.path == '/auth/refresh') {
        refreshes++;
        return http.Response(
            jsonEncode({'access_token': 'new', 'refresh_token': 'r2'}), 200);
      }
      return request.headers['Authorization'] == 'Bearer new'
          ? http.Response('[]', 200)
          : http.Response('{"detail":"expired"}', 401);
    });
    await api.restore();
    await Future.wait([api.get('/trips'), api.get('/cities')]);
    expect(refreshes, 1);
    expect(store.data['refresh'], 'r2');
  });

  test('rejected refresh signs the user out', () async {
    final store = MemoryStore()..data.addAll({'access': 'a', 'refresh': 'r'});
    final api = client(
        store, (_) async => http.Response('{"detail":"no"}', 401));
    await api.restore();
    await expectLater(api.get('/trips'), throwsA(isA<ApiException>()));
    expect(api.signedIn.value, isFalse);
    expect(store.data, isEmpty);
  });

  test('network failure keeps the session', () async {
    final store = MemoryStore()..data.addAll({'access': 'a', 'refresh': 'r'});
    final api = client(store, (_) async => throw http.ClientException('x'));
    await api.restore();
    await expectLater(api.get('/trips'),
        throwsA(predicate((e) => e is ApiException && e.isOffline)));
    expect(api.signedIn.value, isTrue);
  });

  testWidgets('sign-in form validates before calling the server',
      (tester) async {
    var calls = 0;
    final api = client(MemoryStore(), (_) async {
      calls++;
      return http.Response('{}', 200);
    });
    await tester.pumpWidget(TravelGuardApp(api: api));
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(calls, 0);
  });
}
