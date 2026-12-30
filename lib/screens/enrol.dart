import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/api.dart';
import '../widgets/kit.dart';

class EnrolScreen extends StatefulWidget {
  const EnrolScreen({super.key});

  @override
  State<EnrolScreen> createState() => _EnrolScreenState();
}

class _EnrolScreenState extends State<EnrolScreen> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null) setState(() => _text.text = d!.text!.trim());
  }

  Future<void> _join() async {
    final raw = _text.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.session.enrol(raw);
    } on ApiError catch (e) {
      setState(() => _error = switch (e.code) {
            'invite_expired' => 'This link or code is out of date. Ask for a new one.',
            'invite_revoked' => 'Link revoked, ask for a new one.',
            'code_locked' => 'Too many wrong codes. Try again in ${((e.retryAfter ?? 600) / 60).ceil()} minutes.',
            'app_check_failed' => 'Could not verify this device. Try again.',
            'offline' => 'No signal. Connect and try again.',
            _ => e.message,
          });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 28, 24, 24), children: [
            const Align(alignment: Alignment.centerLeft, child: Mark(size: 56)),
            const SizedBox(height: 28),
            const Text('Join the model test', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -0.5)),
            const SizedBox(height: 12),
            const Text('Paste the invite code or link you were sent. You need no account.', style: TextStyle(fontSize: 16.5, color: Brand.muted, height: 1.4)),
            const SizedBox(height: 28),
            TextField(
              controller: _text,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _join(),
              decoration: InputDecoration(
                hintText: 'Invite code or link',
                suffixIcon: IconButton(onPressed: _paste, icon: const Icon(Icons.content_paste), tooltip: 'Paste'),
              ),
            ),
            if (_error != null) ...[const SizedBox(height: 14), Banner2(_error!, color: Brand.bad, icon: Icons.error_outline)],
            const SizedBox(height: 18),
            FilledButton(onPressed: _busy ? null : _join, child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('Join')),
            const SizedBox(height: 18),
            const Text('If you opened a link and landed here, open the link again.', textAlign: TextAlign.center, style: TextStyle(color: Brand.muted, fontSize: 14)),
          ]),
        ),
      );
}
