import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';

/// Sets the two consents inside what the cohort allows (plan D8).
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key, this.first = false});

  final bool first;

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool? _review, _training;

  @override
  Widget build(BuildContext context) {
    final s = context.session;
    final tasks = s.config?.tasks ?? const [];
    final canReview = tasks.isEmpty || tasks.any((t) => t.reviewCeiling);
    final canTrain = canReview && (tasks.isEmpty || tasks.any((t) => t.trainingCeiling));
    final review = (_review ?? s.reviewConsent) && canReview;
    final training = (_training ?? s.trainingConsent) && review && canTrain;
    return Scaffold(
      appBar: widget.first ? null : AppBar(title: const Text('Consent')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          if (widget.first) const SizedBox(height: 16),
          const Text('Your photos', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
          const SizedBox(height: 12),
          const Text('The app runs the model on your phone and sends each photo, what the model found, and your feedback to the Elitale team, with how long you took and how many edits you made. We use them to check the model and to make it better.', style: TextStyle(fontSize: 16, height: 1.45, color: Brand.muted)),
          const SizedBox(height: 22),
          Card(
            child: Column(children: [
              SwitchListTile(
                value: review,
                onChanged: canReview ? (v) => setState(() => _review = v) : null,
                title: const Text('Staff may look at my photos', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('A reviewer may open a photo to check the model against what is on it.'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              ),
              const Divider(),
              SwitchListTile(
                value: training,
                onChanged: (canTrain && review) ? (v) => setState(() => _training = v) : null,
                title: const Text('Train the model on my photos', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(review ? 'Checked photos may go into the data that teaches the next model.' : 'Needs the switch above.'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          const Text('Photos are not blurred. Do not photograph people. You can delete any photo from History, or all your data from Settings.', style: TextStyle(fontSize: 14, color: Brand.muted, height: 1.4)),
          const SizedBox(height: 26),
          FilledButton(
            onPressed: () async {
              await s.setConsent(review, training);
              if (!widget.first && context.mounted) Navigator.pop(context);
            },
            child: Text(widget.first ? 'Accept and continue' : 'Save'),
          ),
        ]),
      ),
    );
  }
}
