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
    required this.heroGradient,
    required this.heroBorder,
    required this.heroInk,
    required this.heroMuted,
    required this.heroAction,
    required this.onHeroAction,
    required this.countdownBg,
    required this.countdownInk,
    required this.correct,
    required this.correctBg,
    required this.correctBorder,
    required this.wrong,
    required this.wrongBg,
    required this.wrongBorder,
    required this.favorite,
    required this.selectedBg,
  });

  static BrushColors of(BuildContext context) =>
      Theme.of(context).extension<BrushColors>()!;

  final LinearGradient heroGradient;
  final Color heroBorder;
  final Color heroInk;
  final Color heroMuted;
  final Color heroAction;
  final Color onHeroAction;
  final Color countdownBg;
  final Color countdownInk;
  final Color correct;
  final Color correctBg;
  final Color correctBorder;
  final Color wrong;
  final Color wrongBg;
  final Color wrongBorder;
  final Color favorite;
  final Color selectedBg;

  @override
  BrushColors copyWith({
    LinearGradient? heroGradient,
    Color? heroBorder,
    Color? heroInk,
    Color? heroMuted,
    Color? heroAction,
    Color? onHeroAction,
    Color? countdownBg,
    Color? countdownInk,
    Color? correct,
    Color? correctBg,
    Color? correctBorder,
    Color? wrong,
    Color? wrongBg,
    Color? wrongBorder,
    Color? favorite,
    Color? selectedBg,
  }) => BrushColors(
    heroGradient: heroGradient ?? this.heroGradient,
    heroBorder: heroBorder ?? this.heroBorder,
    heroInk: heroInk ?? this.heroInk,
    heroMuted: heroMuted ?? this.heroMuted,
    heroAction: heroAction ?? this.heroAction,
    onHeroAction: onHeroAction ?? this.onHeroAction,
    countdownBg: countdownBg ?? this.countdownBg,
    countdownInk: countdownInk ?? this.countdownInk,
    correct: correct ?? this.correct,
    correctBg: correctBg ?? this.correctBg,
    correctBorder: correctBorder ?? this.correctBorder,
    wrong: wrong ?? this.wrong,
    wrongBg: wrongBg ?? this.wrongBg,
    wrongBorder: wrongBorder ?? this.wrongBorder,
    favorite: favorite ?? this.favorite,
    selectedBg: selectedBg ?? this.selectedBg,
  );

  @override
  BrushColors lerp(BrushColors? other, double t) {
    if (other == null) return this;
    return BrushColors(
      heroGradient: LinearGradient.lerp(heroGradient, other.heroGradient, t)!,
      heroBorder: Color.lerp(heroBorder, other.heroBorder, t)!,
      heroInk: Color.lerp(heroInk, other.heroInk, t)!,
      heroMuted: Color.lerp(heroMuted, other.heroMuted, t)!,
      heroAction: Color.lerp(heroAction, other.heroAction, t)!,
      onHeroAction: Color.lerp(onHeroAction, other.onHeroAction, t)!,
      countdownBg: Color.lerp(countdownBg, other.countdownBg, t)!,
      countdownInk: Color.lerp(countdownInk, other.countdownInk, t)!,
      correct: Color.lerp(correct, other.correct, t)!,
      correctBg: Color.lerp(correctBg, other.correctBg, t)!,
      correctBorder: Color.lerp(correctBorder, other.correctBorder, t)!,
      wrong: Color.lerp(wrong, other.wrong, t)!,
      wrongBg: Color.lerp(wrongBg, other.wrongBg, t)!,
      wrongBorder: Color.lerp(wrongBorder, other.wrongBorder, t)!,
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
    final (
      canvas,
      paper,
      border,
      primary,
      ink,
      muted,
      onPrimary,
      brush,
    ) = switch (skin) {
      ReadingSkin.apple => const (
        Color(0xFFF4F6FA),
        Color(0xFFFFFFFF),
        Color(0xFFE8EDF5),
        Color(0xFF2563EB),
        Color(0xFF0F172A),
        Color(0xFF64748B),
        Color(0xFFFFFFFF),
        BrushColors(
          heroGradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFFFFF), Color(0xFFF1F6FF)],
          ),
          heroBorder: Color(0xFFDBE7FE),
          heroInk: Color(0xFF0F172A),
          heroMuted: Color(0xFF64748B),
          heroAction: Color(0xFF2563EB),
          onHeroAction: Color(0xFFFFFFFF),
          countdownBg: Color(0xFFFFF7ED),
          countdownInk: Color(0xFFC2410C),
          correct: Color(0xFF059669),
          correctBg: Color(0xFFECFDF5),
          correctBorder: Color(0xFF6EE7B7),
          wrong: Color(0xFFDC2626),
          wrongBg: Color(0xFFFEF2F2),
          wrongBorder: Color(0xFFFCA5A5),
          favorite: Color(0xFF9A590B),
          selectedBg: Color(0xFFEDF3FF),
        ),
      ),
      ReadingSkin.paper => const (
        Color(0xFFF5EFE4),
        Color(0xFFFCF9F2),
        Color(0xFFE5DCCB),
        Color(0xFF1F5C4D),
        Color(0xFF26211B),
        Color(0xFF736A5E),
        Color(0xFFFCF9F2),
        BrushColors(
          heroGradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFCF9F2), Color(0xFFF1ECE0)],
          ),
          heroBorder: Color(0xFFDDD2BE),
          heroInk: Color(0xFF26211B),
          heroMuted: Color(0xFF736A5E),
          heroAction: Color(0xFF1F5C4D),
          onHeroAction: Color(0xFFFCF9F2),
          countdownBg: Color(0xFFF8ECD7),
          countdownInk: Color(0xFF9A5B13),
          correct: Color(0xFF216E4E),
          correctBg: Color(0xFFE6F4EC),
          correctBorder: Color(0xFF84C5A3),
          wrong: Color(0xFFB9382C),
          wrongBg: Color(0xFFFCEBE8),
          wrongBorder: Color(0xFFE6A099),
          favorite: Color(0xFF8D5112),
          selectedBg: Color(0xFFE6EFE8),
        ),
      ),
      ReadingSkin.midnight => const (
        Color(0xFF0E1117),
        Color(0xFF161C26),
        Color(0xFF242E3F),
        Color(0xFF5B8DEF),
        Color(0xFFF1F5F9),
        Color(0xFF94A3B8),
        Color(0xFF0E1117),
        BrushColors(
          heroGradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1A2333), Color(0xFF141923)],
          ),
          heroBorder: Color(0xFF2A3954),
          heroInk: Color(0xFFF1F5F9),
          heroMuted: Color(0xFF94A3B8),
          heroAction: Color(0xFF5B8DEF),
          onHeroAction: Color(0xFFFFFFFF),
          countdownBg: Color(0x24FBBF24),
          countdownInk: Color(0xFFFBBF24),
          correct: Color(0xFF34D399),
          correctBg: Color(0x2434D399),
          correctBorder: Color(0x7334D399),
          wrong: Color(0xFFFB7185),
          wrongBg: Color(0x24FB7185),
          wrongBorder: Color(0x73FB7185),
          favorite: Color(0xFFFBBF24),
          selectedBg: Color(0xFF213552),
        ),
      ),
      ReadingSkin.mint => const (
        Color(0xFFF1F7F5),
        Color(0xFFFFFFFF),
        Color(0xFFDFEEE9),
        Color(0xFF0D9488),
        Color(0xFF142E29),
        Color(0xFF5D7570),
        Color(0xFF082F29),
        BrushColors(
          heroGradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0D9488), Color(0xFF14B8A6)],
          ),
          heroBorder: Color(0xFF0D9488),
          heroInk: Color(0xFFFFFFFF),
          heroMuted: Color(0xD1FFFFFF),
          heroAction: Color(0xFFFFFFFF),
          onHeroAction: Color(0xFF0D9488),
          countdownBg: Color(0xFFFEF3C7),
          countdownInk: Color(0xFFB45309),
          correct: Color(0xFF059669),
          correctBg: Color(0xFFECFDF5),
          correctBorder: Color(0xFF6EE7B7),
          wrong: Color(0xFFE11D48),
          wrongBg: Color(0xFFFFF1F2),
          wrongBorder: Color(0xFFFDA4AF),
          favorite: Color(0xFF9A590B),
          selectedBg: Color(0xFFE0F5EF),
        ),
      ),
    };
    final dark = skin == ReadingSkin.midnight;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: primary,
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: primary,
          onPrimary: onPrimary,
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
