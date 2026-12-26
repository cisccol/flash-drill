import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

enum ReadingSkin { apple, paper, midnight, mint }

class StudyPrefs {
  const StudyPrefs({
    this.activeDeckId,
    this.autoAdvanceOnCorrect = true,
    this.slayThreshold = 1,
    this.readingSkin = ReadingSkin.apple,
    this.fontScale = 1.0,
  }) : assert(slayThreshold == 1 || slayThreshold == 2),
       assert(fontScale > 0 && fontScale < double.infinity);

  final String? activeDeckId;
  final bool autoAdvanceOnCorrect;
  final int slayThreshold;
  final ReadingSkin readingSkin;
  final double fontScale;

  StudyPrefs copyWith({
    String? activeDeckId,
    bool clearActiveDeckId = false,
    bool? autoAdvanceOnCorrect,
    int? slayThreshold,
    ReadingSkin? readingSkin,
    double? fontScale,
  }) => StudyPrefs(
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
      return StudyPrefs(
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
