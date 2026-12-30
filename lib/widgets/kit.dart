import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';

/// The Elitale mark: a white E on a teal disc.
class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(child: Image.asset('assets/brand/mark.png', width: size, height: size));
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = Brand.teal, this.icon, this.filled = false});

  final String text;
  final Color color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: filled ? color : color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: filled ? Colors.white : color), const SizedBox(width: 5)],
          Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: filled ? Colors.white : color)),
        ]),
      );
}

/// An inline message that is not a dialog (plan D17).
class Banner2 extends StatelessWidget {
  const Banner2(this.text, {super.key, this.color = Brand.warn, this.icon = Icons.info_outline, this.action, this.onAction});

  final String text;
  final Color color;
  final IconData icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: 0.3))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, color: color, size: 20)),
          const SizedBox(width: 10),
          Expanded(child: Padding(padding: const EdgeInsets.only(top: 1, right: 6), child: Text(text, style: const TextStyle(fontSize: 14.5, height: 1.35, color: Brand.ink)))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: Brand.muted))),
          ?trailing,
        ]),
      );
}

String niceTime(String iso) {
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return '';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 7) return '${d.inDays} d ago';
  return '${t.day}/${t.month}/${t.year}';
}

String showCode(String c) => c.length == 11 ? '${c.substring(0, 5)} ${c.substring(5, 10)} ${c.substring(10)}' : c;
