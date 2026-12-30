import 'package:flutter_test/flutter_test.dart';
import 'package:yolo_test/core/flag.dart';
import 'package:yolo_test/ml/prediction.dart';

Box box(String cls, double conf) => Box(cls: cls, conf: conf, x: 0.1, y: 0.1, w: 0.1, h: 0.1);

void main() {
  const cfg = FlagCfg();

  test('a clear single-material load is not flagged', () {
    final f = assessLoad([for (var i = 0; i < 20; i++) box('billet', 0.9)], cfg);
    expect(f.flagged, isFalse);
    expect(f.confidence, 1.0);
  });

  test('an empty load, faint pieces and a mixed load are flagged', () {
    expect(assessLoad(const [], cfg).reasons, ['empty']);
    expect(assessLoad([for (var i = 0; i < 10; i++) box('billet', i < 7 ? 0.9 : 0.3)], cfg).reasons, ['weak']);
    expect(assessLoad([for (var i = 0; i < 10; i++) box(i < 7 ? 'billet' : 'round', 0.9)], cfg).reasons, ['mixed']);
  });
}
