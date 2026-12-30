import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';

/// A screen that replaces the app and has no bar: revoked, blocked, update.
class StopScreen extends StatelessWidget {
  const StopScreen({super.key, required this.title, required this.body, required this.icon});

  final String title, body;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 56, color: Brand.teal),
                const SizedBox(height: 20),
                Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: Brand.muted, height: 1.4)),
              ]),
            ),
          ),
        ),
      );
}
