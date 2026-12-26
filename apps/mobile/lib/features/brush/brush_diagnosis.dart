import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../core/database/app_database.dart';
import '../../core/widgets/safe_math_markdown.dart';
import 'brush_ui.dart';

class BrushDiagnosisButton extends ConsumerWidget {
  const BrushDiagnosisButton({
    required this.wrongQuestions,
    this.contextTitle,
    super.key,
  });

  final List<DeckQuestion> wrongQuestions;
  final String? contextTitle;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final service = ref.read(deckAiServiceProvider);
    late final diagnosis = service.diagnoseWeaknesses(
      wrongQuestions: wrongQuestions,
      contextTitle: contextTitle,
    );
    final openSettings = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Text(
                'AI 考情复盘',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 14),
              FutureBuilder<String>(
                future: diagnosis,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: '正在复盘',
                        ),
                      ),
                    );
                  }
                  if (snapshot.error case final error?) {
                    if (needsBrushApiKey(error)) {
                      return BrushApiKeyNotice(
                        onOpenSettings: () => Navigator.pop(sheetContext, true),
                      );
                    }
                    return Text(brushError(error, 'AI 暂时无法复盘，请重试。'));
                  }
                  return SafeMathMarkdown(snapshot.requireData);
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (openSettings == true && context.mounted) context.push('/settings');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => FilledButton.tonalIcon(
    onPressed: () => _open(context, ref),
    icon: const Icon(Icons.auto_awesome_outlined, size: 18),
    label: const Text('AI 考情复盘'),
  );
}
