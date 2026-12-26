import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app_providers.dart';
import 'app/app_router.dart';
import 'app/app_theme.dart';
import 'core/storage/study_prefs.dart';

void main() => runApp(const ProviderScope(child: SmartMistakeBookApp()));

class SmartMistakeBookApp extends ConsumerWidget {
  const SmartMistakeBookApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: '错题小助手',
    debugShowCheckedModeBanner: false,
    scrollBehavior: const MaterialScrollBehavior().copyWith(
      dragDevices: {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      },
    ),
    theme: AppTheme.forSkin(
      ref.watch(studyPrefsProvider).value?.readingSkin ?? ReadingSkin.light,
    ),
    locale: const Locale('zh'),
    supportedLocales: const [Locale('zh'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    routerConfig: ref.watch(routerProvider),
  );
}
