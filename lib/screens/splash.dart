import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';
import '../widgets/kit.dart';

/// Follows the native splash: the same deep teal, then the mark, the name and the line settle in.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mark = CurvedAnimation(parent: _c, curve: const Interval(0, 0.6, curve: Curves.easeOutBack));
    final text = CurvedAnimation(parent: _c, curve: const Interval(0.35, 1, curve: Curves.easeOut));
    return Scaffold(
      backgroundColor: Brand.deep,
      body: Stack(children: [
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ScaleTransition(scale: Tween(begin: 0.82, end: 1.0).animate(mark), child: FadeTransition(opacity: mark.drive(Tween(begin: 0.0, end: 1.0)), child: const Mark(size: 112))),
            const SizedBox(height: 26),
            FadeTransition(
              opacity: text,
              child: SlideTransition(
                position: text.drive(Tween(begin: const Offset(0, 0.25), end: Offset.zero)),
                child: Column(children: const [
                  Text('Elitale', style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -0.5)),
                  SizedBox(height: 6),
                  Text('Model test', style: TextStyle(color: Brand.mint, fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: 1.2)),
                ]),
              ),
            ),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 40,
          child: FadeTransition(opacity: text, child: const Text('Elitale Softwares Private Limited · elitale.com', textAlign: TextAlign.center, style: TextStyle(color: Color(0x99FFFFFF), fontSize: 12))),
        ),
      ]),
    );
  }
}
