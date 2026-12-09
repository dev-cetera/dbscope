import 'package:dbscope/connection/auto_connect.dart';
import 'package:flutter_test/flutter_test.dart';

/// A reader that answers when [variable] is set, with an opener that
/// records its call in [opened].
AutoConnectReader _readerFor(String variable, List<String> opened) =>
    (launch) => launch.environment.containsKey(variable) ? () async => opened.add(variable) : null;

void main() {
  group('AutoConnectRegistry.openerForLaunch', () {
    late List<String> opened;

    setUp(() {
      opened = [];
      AutoConnectRegistry.instance
        ..register('test-a', _readerFor('TEST_AUTO_A', opened))
        ..register('test-b', _readerFor('TEST_AUTO_B', opened));
    });

    test('is null when no reader finds a connection', () {
      expect(AutoConnectRegistry.instance.openerForLaunch(const AppLaunch()), isNull);
    });

    test("answers the one reader's opener", () async {
      final open = AutoConnectRegistry.instance.openerForLaunch(
        const AppLaunch(environment: {'TEST_AUTO_B': '1'}),
      );
      await open!();
      expect(opened, ['TEST_AUTO_B']);
    });

    test('two readers answering at once is a conflict', () {
      expect(
        () => AutoConnectRegistry.instance.openerForLaunch(
          const AppLaunch(environment: {'TEST_AUTO_A': '1', 'TEST_AUTO_B': '1'}),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('test-a'), contains('test-b')),
          ),
        ),
      );
    });
  });
}
