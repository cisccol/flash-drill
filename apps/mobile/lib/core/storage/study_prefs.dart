import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

enum ReadingSkin { apple, paper, midnight, mint }

class StudyPrefs {
  const StudyPrefs({
    String? activeDeckId,
    bool autoAdvanceOnCorrect = true,
    int slayThreshold = 1,
    ReadingSkin readingSkin = ReadingSkin.apple,
    double fontScale = 1.0,
  }) : this._(
         activeDeckId: activeDeckId,
         autoAdvanceOnCorrect: autoAdvanceOnCorrect,
         slayThreshold: slayThreshold,
         readingSkin: readingSkin,
         fontScale: fontScale,
         typePositions: const {},
       );

  const StudyPrefs._({
    required this.typePositions,
    required this.activeDeckId,
    required this.autoAdvanceOnCorrect,
    required this.slayThreshold,
    required this.readingSkin,
    required this.fontScale,
  }) : assert(slayThreshold == 1 || slayThreshold == 2),
       assert(fontScale > 0 && fontScale < double.infinity);

  final String? activeDeckId;
  final bool autoAdvanceOnCorrect;
  final int slayThreshold;
  final ReadingSkin readingSkin;
  final double fontScale;
  final Map<String, int> typePositions;

  int typePositionFor(String deckId, String questionType) =>
      typePositions['$deckId:$questionType'] ?? 0;

  StudyPrefs withTypePosition(
    String deckId,
    String questionType,
    int position,
  ) {
    final positions = Map.of(typePositions);
    final key = '$deckId:$questionType';
    if (position <= 0) {
      positions.remove(key);
    } else {
      positions[key] = position;
    }
    return copyWith(typePositions: positions);
  }

  StudyPrefs withoutDeckTypePositions(String deckId) => copyWith(
    typePositions: Map.of(typePositions)
      ..removeWhere((key, _) => key.startsWith('$deckId:')),
  );

  StudyPrefs copyWith({
    String? activeDeckId,
    bool clearActiveDeckId = false,
    bool? autoAdvanceOnCorrect,
    int? slayThreshold,
    ReadingSkin? readingSkin,
    double? fontScale,
    Map<String, int>? typePositions,
  }) => StudyPrefs._(
    typePositions: typePositions == null
        ? this.typePositions
        : Map.unmodifiable(typePositions),
    activeDeckId: clearActiveDeckId ? null : activeDeckId ?? this.activeDeckId,
    autoAdvanceOnCorrect: autoAdvanceOnCorrect ?? this.autoAdvanceOnCorrect,
    slayThreshold: slayThreshold ?? this.slayThreshold,
    readingSkin: readingSkin ?? this.readingSkin,
    fontScale: fontScale ?? this.fontScale,
  );
}

class StudyPrefsStore {
  StudyPrefsStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const _prefsKey = 'study_prefs_v2';

  final SharedPreferencesAsync _preferences;
  Future<void> _pending = Future.value();

  Future<StudyPrefs> load() async {
    final raw = await _preferences.getString(_prefsKey);
    if (raw == null) return const StudyPrefs();
    try {
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return const StudyPrefs();
      final deckId = data['activeDeckId'];
      final advance = data['autoAdvanceOnCorrect'];
      final scale = data['fontScale'];
      final positions = data['typePositions'];
      return StudyPrefs._(
        typePositions: Map.unmodifiable({
          if (positions is Map<String, dynamic>)
            for (final entry in positions.entries)
              if (entry.value case final int value when value >= 0)
                entry.key: value,
        }),
        activeDeckId: deckId is String && deckId.isNotEmpty ? deckId : null,
        autoAdvanceOnCorrect: advance is bool ? advance : true,
        slayThreshold: data['slayThreshold'] == 2 ? 2 : 1,
        readingSkin: switch (data['readingSkin']) {
          'light' || 'apple' => ReadingSkin.apple,
          'warm' || 'paper' => ReadingSkin.paper,
          'dark' || 'midnight' => ReadingSkin.midnight,
          'mint' => ReadingSkin.mint,
          _ => ReadingSkin.apple,
        },
        fontScale: scale is num && scale.isFinite && scale > 0
            ? scale.toDouble()
            : 1,
      );
    } on FormatException {
      return const StudyPrefs();
    }
  }

  Future<void> save(StudyPrefs prefs) async {
    await update((_) => prefs);
  }

  Future<StudyPrefs> update(StudyPrefs Function(StudyPrefs) change) {
    final operation = _pending.then((_) async {
      final prefs = change(await load());
      await _preferences.setString(
        _prefsKey,
        jsonEncode({
          'activeDeckId': prefs.activeDeckId,
          'typePositions': prefs.typePositions,
          'autoAdvanceOnCorrect': prefs.autoAdvanceOnCorrect,
          'slayThreshold': prefs.slayThreshold == 2 ? 2 : 1,
          'readingSkin': prefs.readingSkin.name,
          'fontScale': prefs.fontScale.isFinite && prefs.fontScale > 0
              ? prefs.fontScale
              : 1,
        }),
      );
      return prefs;
    });
    // A failed write must not prevent later preference changes.
    _pending = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }
}
