import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';
import '../ml/heat.dart';
import '../widgets/kit.dart';

/// The screen that shows the heat number flow while it runs: a sweep while the Count model finds the pieces,
/// then each piece lights up in turn as the reader turns it upright and reads it, and the numbers collect below.
class HeatProgressScreen extends StatefulWidget {
  const HeatProgressScreen({super.key, required this.file, required this.progress});

  final File file;
  final HeatProgress progress;

  @override
  State<HeatProgressScreen> createState() => _HeatProgressScreenState();
}

class _HeatProgressScreenState extends State<HeatProgressScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.progress;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Brand.deep,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: p,
            builder: (context, _) => Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                child: Row(children: [
                  const Icon(Icons.manage_search, color: Brand.mint),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Reading heat numbers', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800))),
                  Pill('On this phone', color: Brand.mint, icon: Icons.smartphone),
                ]),
              ),
              _steps(p),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: p.width / p.height,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Stack(fit: StackFit.expand, children: [
                          Image.file(widget.file, fit: BoxFit.fill),
                          AnimatedBuilder(
                            animation: _loop,
                            builder: (_, _) => CustomPaint(painter: _PiecePainter(p, _loop.value)),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
              _status(p),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _steps(HeatProgress p) {
    Widget step(String label, int n, bool on, bool finished) => Expanded(
          child: Column(children: [
            Container(
              height: 4,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(color: finished ? Brand.mint : (on ? Brand.mint.withValues(alpha: 0.5) : Colors.white24), borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 6),
            Text('$n  $label', style: TextStyle(color: on || finished ? Colors.white : Colors.white54, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
        );
    final s = p.stage;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 17),
      child: Row(children: [
        step('Find pieces', 1, s == HeatStage.finding, s.index > 0),
        step('Read each', 2, s == HeatStage.reading, s.index > 1),
        step('Group', 3, s == HeatStage.grouping, s.index > 2),
      ]),
    );
  }

  Widget _status(HeatProgress p) {
    final reading = p.stage == HeatStage.reading;
    final cur = p.current >= 0 ? p.reads[p.current] : null;
    final numbers = p.numbers;
    final headline = switch (p.stage) {
      HeatStage.finding => 'Finding the pieces',
      HeatStage.reading => p.total == 0 ? 'No pieces found' : 'Reading piece ${(p.current + 1).clamp(1, p.total)} of ${p.total}',
      HeatStage.grouping => 'Grouping the numbers',
      HeatStage.done => 'Done',
    };
    final detail = switch (p.stage) {
      HeatStage.finding => 'The Count model looks for every piece on the load.',
      HeatStage.reading => p.turns == 0 ? 'Reading the digits.' : 'Turning the piece to find which side is up.',
      HeatStage.grouping => 'Putting equal reads together.',
      HeatStage.done => '',
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(headline, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Brand.ink))),
          if (reading && p.turns != 0) _Turning(turns: p.turns),
        ]),
        const SizedBox(height: 4),
        Text(detail, style: const TextStyle(fontSize: 13, color: Brand.muted)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            minHeight: 8,
            value: p.stage == HeatStage.finding ? null : (p.total == 0 ? 1 : p.done / p.total),
            backgroundColor: Brand.line,
            color: Brand.teal,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 44,
          child: numbers.isEmpty
              ? Align(alignment: Alignment.centerLeft, child: Text(cur != null && cur.text.isNotEmpty ? 'Seeing ${cur.text}' : 'No number read yet', style: const TextStyle(color: Brand.muted, fontWeight: FontWeight.w600)))
              : ListView(scrollDirection: Axis.horizontal, children: [
                  for (final n in numbers)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Brand.good.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                        child: Row(children: [
                          Text(n.key, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1, color: Brand.ink)),
                          const SizedBox(width: 8),
                          Text('×${n.value}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Brand.good)),
                        ]),
                      ),
                    ),
                ]),
        ),
      ]),
    );
  }
}

class _Turning extends StatelessWidget {
  const _Turning({required this.turns});

  final int turns;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: turns == 3 ? -0.25 : turns / 4),
        duration: const Duration(milliseconds: 220),
        builder: (_, v, child) => RotationTransition(turns: AlwaysStoppedAnimation(v), child: child),
        child: const Icon(Icons.arrow_upward, color: Brand.teal),
      );
}

class _PiecePainter extends CustomPainter {
  _PiecePainter(this.p, this.t) : super(repaint: p);

  final HeatProgress p;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (p.stage == HeatStage.finding) {
      final y = size.height * (t < 0.5 ? t * 2 : 2 - t * 2);
      canvas.drawRect(Rect.fromLTWH(0, y - 24, size.width, 48), Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Brand.mint.withValues(alpha: 0), Brand.mint.withValues(alpha: 0.45), Brand.mint.withValues(alpha: 0)]).createShader(Rect.fromLTWH(0, y - 24, size.width, 48)));
      return;
    }
    final stroke = Paint()..style = PaintingStyle.stroke..strokeWidth = 2;
    final fill = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < p.pieces.length; i++) {
      final b = p.pieces[i];
      final r = Rect.fromLTWH(b.x * size.width, b.y * size.height, b.w * size.width, b.h * size.height);
      final read = p.reads[i];
      if (i == p.current) {
        final pulse = 0.5 + 0.5 * (t < 0.5 ? t * 2 : 2 - t * 2);
        fill.color = const Color(0xFFFFC857).withValues(alpha: 0.25 + 0.25 * pulse);
        stroke
          ..color = const Color(0xFFFFC857)
          ..strokeWidth = 3.5;
        canvas.drawRect(r, fill);
        canvas.drawRect(r.inflate(2 * pulse), stroke);
      } else if (read != null) {
        final ok = read.accepted;
        fill.color = (ok ? Brand.good : Brand.bad).withValues(alpha: ok ? 0.28 : 0.12);
        stroke
          ..color = ok ? const Color(0xFF6BE3A5) : Colors.white54
          ..strokeWidth = 2;
        canvas.drawRect(r, fill);
        canvas.drawRect(r, stroke);
        if (ok && r.width > 34) _label(canvas, read.text, r);
      } else {
        stroke
          ..color = Brand.mint.withValues(alpha: 0.8)
          ..strokeWidth = 1.5;
        canvas.drawRect(r, stroke);
      }
    }
  }

  void _label(Canvas canvas, String text, Rect r) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: Colors.white, fontSize: (r.width / (text.length + 1)).clamp(8, 15).toDouble(), fontWeight: FontWeight.w800, backgroundColor: const Color(0xAA000000))),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: r.width);
    tp.paint(canvas, Offset(r.left + (r.width - tp.width) / 2, r.top + (r.height - tp.height) / 2));
  }

  @override
  bool shouldRepaint(_PiecePainter old) => true;
}
