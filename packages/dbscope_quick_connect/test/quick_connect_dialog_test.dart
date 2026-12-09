// Contract: File ▸ Quick connect… takes one address and connects.
//
// - Connect with a good address fetches the offer, connects it and closes
//   the dialog.
// - A refusal stays in the dialog as the tool's own sentence, and so does
//   a bad address, with nothing fetched.

import 'dart:convert';

import 'package:dbscope_quick_connect/src/offer_fetcher.dart';
import 'package:dbscope_quick_connect/src/quick_connect.dart';
import 'package:dbscope_quick_connect/src/ui/quick_connect_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fakes.dart';
import 'support/offers.dart';

class _Setup {
  _Setup(http.Response answer) {
    quickConnect = QuickConnect(
      fetcher: QuickConnectFetcher(
        MockClient((_) async {
          fetches++;
          return answer;
        }),
      ),
      target: target,
      now: () => DateTime.utc(2026, 12, 9, 10),
      startTimer: ManualTimer.new,
    );
  }

  late final QuickConnect quickConnect;
  final target = FakeTarget();
  var fetches = 0;
}

Future<void> _openDialog(WidgetTester tester, QuickConnect quickConnect) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showQuickConnectDialog(context, quickConnect: quickConnect),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _connect(WidgetTester tester, String address) async {
  await tester.enterText(find.byType(TextField), address);
  await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
  // The fetch is a real future (MockClient), so let it finish outside the
  // fake clock.
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('connects and closes', (tester) async {
    final setup = _Setup(http.Response(pgProxyOfferJson(), 200));
    await _openDialog(tester, setup.quickConnect);
    expect(find.text('Quick connect'), findsOneWidget);

    await _connect(tester, '127.0.0.1:5000/secret/offer');
    expect(setup.target.connected.single.name, 'Example (local)');
    expect(find.text('Quick connect'), findsNothing);
  });

  testWidgets("shows the tool's refusal and stays open", (tester) async {
    final setup = _Setup(
      http.Response(jsonEncode({'error': 'This account may not query the database.'}), 403),
    );
    await _openDialog(tester, setup.quickConnect);

    await _connect(tester, '127.0.0.1:5000/secret/offer');
    expect(
      find.text("The connection's provider refused: This account may not query the database."),
      findsOneWidget,
    );
    expect(find.text('Quick connect'), findsOneWidget);
    expect(setup.target.connected, isEmpty);
  });

  testWidgets('refuses an address that is not https or this computer, fetching nothing', (
    tester,
  ) async {
    final setup = _Setup(http.Response(pgProxyOfferJson(), 200));
    await _openDialog(tester, setup.quickConnect);

    await _connect(tester, 'http://tools.example.com/offer');
    expect(find.textContaining('https://'), findsOneWidget);
    expect(setup.fetches, 0);
  });
}
