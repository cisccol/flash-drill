import 'package:material_ui/material_ui.dart';

import '../core/storage/study_prefs.dart';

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

@immutable
class BrushColors extends ThemeExtension<BrushColors> {
  const BrushColors({
    required this.correct,
    required this.correctBg,
    required this.wrong,
    required this.wrongBg,
    required this.favorite,
    required this.selectedBg,
  });

  static BrushColors of(BuildContext context) =>
      Theme.of(context).extension<BrushColors>()!;

  final Color correct;
  final Color correctBg;
  final Color wrong;
  final Color wrongBg;
  final Color favorite;
  final Color selectedBg;

  @override
  BrushColors copyWith({
    Color? correct,
    Color? correctBg,
    Color? wrong,
    Color? wrongBg,
    Color? favorite,
    Color? selectedBg,
  }) => BrushColors(
    correct: correct ?? this.correct,
    correctBg: correctBg ?? this.correctBg,
    wrong: wrong ?? this.wrong,
    wrongBg: wrongBg ?? this.wrongBg,
    favorite: favorite ?? this.favorite,
    selectedBg: selectedBg ?? this.selectedBg,
  );

  @override
  BrushColors lerp(BrushColors? other, double t) {
    if (other == null) return this;
    return BrushColors(
      correct: Color.lerp(correct, other.correct, t)!,
      correctBg: Color.lerp(correctBg, other.correctBg, t)!,
      wrong: Color.lerp(wrong, other.wrong, t)!,
      wrongBg: Color.lerp(wrongBg, other.wrongBg, t)!,
      favorite: Color.lerp(favorite, other.favorite, t)!,
      selectedBg: Color.lerp(selectedBg, other.selectedBg, t)!,
    );
  }
}

abstract final class AppTheme {
  static final _themes = {
    for (final skin in ReadingSkin.values) skin: _build(skin),
  };

  static ThemeData forSkin(ReadingSkin skin) => _themes[skin]!;

  static ThemeData _build(ReadingSkin skin) {
    final (canvas, paper, border, primary, ink, muted, brush) = switch (skin) {
      ReadingSkin.light => (
        const Color(0xfff6f7fb),
        Colors.white,
        const Color(0xffe6e8f0),
        const Color(0xff2563eb),
        const Color(0xff111827),
        const Color(0xff64748b),
        const BrushColors(
          correct: Color(0xff16a34a),
          correctBg: Color(0xffedf9f0),
          wrong: Color(0xffdc2626),
          wrongBg: Color(0xfffef0ef),
          favorite: Color(0xff9a590b),
          selectedBg: Color(0xffedf3ff),
        ),
      ),
      ReadingSkin.warm => (
        const Color(0xfff5f0e6),
        const Color(0xfffcf9f2),
        const Color(0xffe3dac9),
        const Color(0xff2456c7),
        const Color(0xff292524),
        const Color(0xff6e6254),
        const BrushColors(
          correct: Color(0xff15713c),
          correctBg: Color(0xffe9f3e6),
          wrong: Color(0xffac2828),
          wrongBg: Color(0xfffae8e3),
          favorite: Color(0xff8d5112),
          selectedBg: Color(0xffe8edfa),
        ),
      ),
      ReadingSkin.dark => (
        const Color(0xff11151d),
        const Color(0xff1a202c),
        const Color(0xff2a3344),
        const Color(0xff60a5fa),
        const Color(0xfff1f5f9),
        const Color(0xffa1aec2),
        const BrushColors(
          correct: Color(0xff4ade80),
          correctBg: Color(0xff193929),
          wrong: Color(0xfff87171),
          wrongBg: Color(0xff422529),
          favorite: Color(0xfffbbf58),
          selectedBg: Color(0xff213754),
        ),
      ),
    };
    final dark = skin == ReadingSkin.dark;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: primary,
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: primary,
          onPrimary: dark ? const Color(0xff101d31) : Colors.white,
          primaryContainer: brush.selectedBg,
          onPrimaryContainer: primary,
          secondaryContainer: brush.selectedBg,
          onSecondaryContainer: primary,
          surface: paper,
          surfaceContainer: canvas,
          surfaceContainerHigh: border,
          onSurface: ink,
          onSurfaceVariant: muted,
          outlineVariant: border,
          error: brush.wrong,
          errorContainer: brush.wrongBg,
          onErrorContainer: ink,
        );
    final base = ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    final text = base.textTheme.apply(bodyColor: ink, displayColor: ink);
    return base.copyWith(
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium!.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.7,
        ),
        titleLarge: text.titleLarge!.copyWith(fontWeight: FontWeight.w700),
        titleMedium: text.titleMedium!.copyWith(fontWeight: FontWeight.w700),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: paper,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: paper,
        indicatorColor: brush.selectedBg,
        elevation: 0,
        height: 66,
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? primary : muted,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: buttonShape,
          minimumSize: const Size(0, 46),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: buttonShape,
          side: BorderSide(color: border),
          minimumSize: const Size(0, 46),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: paper,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 600),
      ),
      extensions: [
        brush,
        MasteryColors(
          mastered: brush.correct,
          vague: brush.favorite,
          weak: brush.wrong,
        ),
      ],
    );
  }
}
