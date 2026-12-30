import 'package:material_ui/material_ui.dart';

/// Elitale colours, taken from the company documents.
class Brand {
  static const teal = Color(0xFF2F6263);
  static const deep = Color(0xFF1F4647);
  static const mint = Color(0xFF9ADBCF);
  static const paper = Color(0xFFF4F7F6);
  static const ink = Color(0xFF14292A);
  static const muted = Color(0xFF5E7374);
  static const line = Color(0xFFDCE5E3);
  static const good = Color(0xFF2E7D5B);
  static const warn = Color(0xFFB7791F);
  static const bad = Color(0xFFB3412F);
  static const font = 'DMSans';
}

ThemeData buildTheme({bool glove = false}) {
  final scheme = ColorScheme.fromSeed(seedColor: Brand.teal, brightness: Brightness.light).copyWith(
    primary: Brand.teal,
    onPrimary: Colors.white,
    secondary: Brand.mint,
    onSecondary: Brand.deep,
    surface: Colors.white,
    onSurface: Brand.ink,
    error: Brand.bad,
  );
  final h = glove ? 64.0 : 52.0;
  const r = BorderRadius.all(Radius.circular(14));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: Brand.font,
    scaffoldBackgroundColor: Brand.paper,
    appBarTheme: const AppBarTheme(backgroundColor: Brand.paper, foregroundColor: Brand.ink, elevation: 0, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: TextStyle(fontFamily: Brand.font, fontSize: 20, fontWeight: FontWeight.w700, color: Brand.ink)),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: Size(64, h), shape: const RoundedRectangleBorder(borderRadius: r), textStyle: const TextStyle(fontFamily: Brand.font, fontSize: 16, fontWeight: FontWeight.w700))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: Size(64, h), foregroundColor: Brand.teal, side: const BorderSide(color: Brand.line, width: 1.5), shape: const RoundedRectangleBorder(borderRadius: r), textStyle: const TextStyle(fontFamily: Brand.font, fontSize: 16, fontWeight: FontWeight.w600))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: Size(48, glove ? 56 : 44), foregroundColor: Brand.teal, textStyle: const TextStyle(fontFamily: Brand.font, fontWeight: FontWeight.w600))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: r, borderSide: const BorderSide(color: Brand.line)),
      enabledBorder: OutlineInputBorder(borderRadius: r, borderSide: const BorderSide(color: Brand.line)),
      focusedBorder: OutlineInputBorder(borderRadius: r, borderSide: const BorderSide(color: Brand.teal, width: 2)),
    ),
    cardTheme: CardThemeData(color: Colors.white, elevation: 0, margin: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: const BorderRadius.all(Radius.circular(18)), side: const BorderSide(color: Brand.line))),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: Brand.mint.withValues(alpha: 0.55), labelTextStyle: WidgetStatePropertyAll(const TextStyle(fontFamily: Brand.font, fontWeight: FontWeight.w600, fontSize: 12))),
    dividerTheme: const DividerThemeData(color: Brand.line, space: 1),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

TextStyle get bigNumber => const TextStyle(fontFamily: Brand.font, fontSize: 72, fontWeight: FontWeight.w800, color: Brand.ink, height: 1.0, fontFeatures: [FontFeature.tabularFigures()]);
