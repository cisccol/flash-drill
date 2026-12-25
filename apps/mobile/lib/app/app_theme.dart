import 'package:material_ui/material_ui.dart';

@immutable
class MasteryColors extends ThemeExtension<MasteryColors> {
  const MasteryColors({
    required this.mastered,
    required this.vague,
    required this.weak,
  });

  final Color mastered;
  final Color vague;
  final Color weak;

  @override
  MasteryColors copyWith({Color? mastered, Color? vague, Color? weak}) =>
      MasteryColors(
        mastered: mastered ?? this.mastered,
        vague: vague ?? this.vague,
        weak: weak ?? this.weak,
      );

  @override
  MasteryColors lerp(MasteryColors? other, double t) => other == null
      ? this
      : MasteryColors(
          mastered: Color.lerp(mastered, other.mastered, t)!,
          vague: Color.lerp(vague, other.vague, t)!,
          weak: Color.lerp(weak, other.weak, t)!,
        );
}

abstract final class AppTheme {
  static const canvas = Color(0xfff7f7f3);
  static const ink = Color(0xff222747);
  static const indigo = Color(0xff4646a3);
  static const teal = Color(0xff26655e);

  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(seedColor: indigo).copyWith(
      primary: indigo,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xffe9e8ff),
      onPrimaryContainer: const Color(0xff24245e),
      secondary: teal,
      secondaryContainer: const Color(0xffdcefeb),
      onSecondaryContainer: const Color(0xff153f3a),
      surface: canvas,
      onSurface: ink,
      onSurfaceVariant: const Color(0xff555971),
      outlineVariant: const Color(0xffdedee6),
    );
    final base = ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      useMaterial3: true,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      appBarTheme: const AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: scheme.primaryContainer,
        elevation: 0,
        height: 72,
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      extensions: const [
        MasteryColors(
          mastered: Color(0xff237259),
          vague: Color(0xff996417),
          weak: Color(0xffa44359),
        ),
      ],
    );
  }
}
