import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app_router.dart';
import 'app/app_theme.dart';

void main() => runApp(const ProviderScope(child: SmartMistakeBookApp()));

class SmartMistakeBookApp extends ConsumerWidget {
  const SmartMistakeBookApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: '错题小助手',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    locale: const Locale('zh'),
    supportedLocales: const [Locale('zh'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    routerConfig: ref.watch(routerProvider),
  );
}
