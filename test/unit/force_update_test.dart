import 'package:ai_interview/update/force_update.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('updateRequired', () {
    test('an old build must update, the current and newer ones need not', () {
      expect(updateRequired(build: 2, minBuild: 5), isTrue);
      expect(updateRequired(build: 5, minBuild: 5), isFalse);
      expect(updateRequired(build: 9, minBuild: 5), isFalse);
    });

    test('a minimum of zero switches it off', () {
      expect(updateRequired(build: 1, minBuild: 0), isFalse);
    });
  });

  group('fetchMinBuild', () {
    Future<int> ask(MockClient client, {bool apple = false}) =>
        fetchMinBuild(baseUrl: 'https://api.test', apple: apple, client: client);

    test('reads the number for this platform', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/v1/app-config');
        return http.Response('{"minBuildAndroid":7,"minBuildIos":3}', 200);
      });
      expect(await ask(client), 7);
      expect(await ask(client, apple: true), 3);
    });

    test('fails open on errors, bad answers and no address', () async {
      expect(await ask(MockClient((_) async => http.Response('', 500))), 0);
      expect(await ask(MockClient((_) async => http.Response('nope', 200))), 0);
      expect(
        await ask(MockClient((_) async => throw http.ClientException('down'))),
        0,
      );
      expect(
        await fetchMinBuild(baseUrl: '', apple: false),
        0,
        reason: 'no backend configured',
      );
    });
  });

  group('ForceUpdateGate', () {
    Widget app({required bool required}) => ProviderScope(
      overrides: [
        updateRequiredProvider.overrideWith((ref) async => required),
      ],
      child: const MaterialApp(
        home: ForceUpdateGate(child: Text('the app')),
      ),
    );

    testWidgets('shows the app when no update is needed', (tester) async {
      await tester.pumpWidget(app(required: false));
      await tester.pumpAndSettle();
      expect(find.text('the app'), findsOneWidget);
      expect(find.byKey(const Key('updateButton')), findsNothing);
    });

    testWidgets('blocks the app when an update is required', (tester) async {
      await tester.pumpWidget(app(required: true));
      await tester.pumpAndSettle();
      expect(find.text('the app'), findsNothing);
      expect(find.text('Update required'), findsOneWidget);
      expect(find.byKey(const Key('updateButton')), findsOneWidget);
    });
  });
}
