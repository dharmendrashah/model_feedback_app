import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/api.dart';
import '../core/bench.dart';
import '../widgets/kit.dart';

/// Staff only (plan D18). Paste the bench token from the admin page, and this phone runs the model under test on the golden and held-out photos.
class BenchScreen extends StatefulWidget {
  const BenchScreen({super.key});

  @override
  State<BenchScreen> createState() => _BenchScreenState();
}

class _BenchScreenState extends State<BenchScreen> {
  final _token = TextEditingController();
  bool _busy = false;
  String _step = '';
  double _done = 0;
  String? _error;
  BenchOutcome? _out;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final session = context.session;
    setState(() {
      _busy = true;
      _error = null;
      _out = null;
    });
    try {
      final out = await BenchRunner(session).run(
        _token.text.trim(),
        onStep: (s, d) {
          if (mounted) {
            setState(() {
              _step = s;
              _done = d;
            });
          }
        },
      );
      if (mounted) setState(() => _out = out);
    } on ApiError catch (e) {
      if (mounted) {
        setState(
          () => _error = e.code == 'not_found'
              ? 'That bench is closed or this phone is not in a supervised cohort.'
              : e.message,
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'The bench stopped. $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _out;
    return Scaffold(
      appBar: AppBar(title: const Text('Device bench')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          children: [
            const Text(
              'For staff phones in a supervised cohort. Start a bench on the admin page, paste its token here, and keep the phone awake until it finishes.',
              style: TextStyle(color: Brand.muted, height: 1.4),
            ),
            const SectionTitle('BENCH TOKEN'),
            TextField(
              controller: _token,
              enabled: !_busy,
              autocorrect: false,
              decoration: const InputDecoration(hintText: 'bch_'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _go,
              child: Text(_busy ? 'Running' : 'Run the bench'),
            ),
            if (_busy) ...[
              const SizedBox(height: 20),
              Text(_step, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _done <= 0 ? null : _done),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Banner2(_error!, color: Brand.bad, icon: Icons.error_outline),
            ],
            if (o != null) ...[
              const SizedBox(height: 16),
              Banner2(
                'Sent ${o.items} results${o.failed > 0 ? ', ${o.failed} photos failed' : ''}. Median ${o.p50} ms, slowest 5% ${o.p95} ms. Finish the bench on the admin page.',
                color: Brand.good,
                icon: Icons.check_circle_outline,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
