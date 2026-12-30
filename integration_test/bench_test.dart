import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yolo_test/app.dart';
import 'package:yolo_test/core/bench.dart';

import 'helpers.dart';

const invite = String.fromEnvironment('INVITE');
const benchToken = String.fromEnvironment('BENCH_TOKEN');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a supervised phone runs the device bench', (tester) async {
    final ctx = await openTestScreen(tester, invite);
    late BenchOutcome out;
    await tester.runAsync(() async {
      out = await BenchRunner(ctx.session).run(benchToken, onStep: (s, d) {});
    });
    // ignore: avoid_print
    print('BENCH items=${out.items} failed=${out.failed} p50=${out.p50} p95=${out.p95}');
    expect(out.items, greaterThan(0));
    expect(out.failed, 0);
  });
}
