import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../core/database/app_database.dart';
import '../../core/models/study_labels.dart';
import '../../core/widgets/safe_math_markdown.dart';
import 'brush_models.dart';
import 'brush_ui.dart';

class BrushQuestionView extends StatelessWidget {
  const BrushQuestionView({
    required this.question,
    required this.fontScale,
    required this.answer,
    required this.grade,
    required this.isExam,
    required this.revealed,
    required this.onAnswer,
    required this.onConfirm,
    required this.onReveal,
    required this.onSelfGrade,
    required this.explanation,
    required this.explanationExpanded,
    required this.onShowExplanation,
    super.key,
  });

  final DeckQuestion question;
  final double fontScale;
  final String answer;
  final bool? grade;
  final bool isExam;
  final bool revealed;
  final ValueChanged<String> onAnswer;
  final VoidCallback onConfirm;
  final VoidCallback onReveal;
  final ValueChanged<bool> onSelfGrade;
  final Widget explanation;
  final bool explanationExpanded;
  final VoidCallback onShowExplanation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parsed = parsedDeckQuestion(question);
    final isJudge = question.questionType == 'judge';
    final isMulti = question.questionType == 'multi_choice';
    final options = isJudge
        ? const [('true', '正确'), ('false', '错误')]
        : [
            for (final (index, option) in parsed.options.indexed)
              (StudyLabels.optionLetter(index), option),
          ];
    final showsOptions =
        StudyLabels.isObjectiveType(question.questionType) &&
        options.isNotEmpty;
    final selected = isMulti ? choiceLetters(answer) : {answer};
    final reference = isMulti
        ? choiceLetters(question.answer)
        : {question.answer};
    final showAnswer = !isExam && (grade != null || revealed);
    return BrushWidth(
      child: ListView(
        key: PageStorageKey('question-${question.id}'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          BrushCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  [
                    brushTypeLabel(question.questionType),
                    if (question.sectionTitle.trim().isNotEmpty)
                      question.sectionTitle.trim(),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium!.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                _ReadingMarkdown(
                  question.stem,
                  size: 19 * fontScale,
                  weight: FontWeight.w600,
                ),
                if (question.figureImagePath case final path?)
                  _QuestionFigure(path: path),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (showsOptions) ...[
            for (final (key, label) in options)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _OptionCard(
                  option: key,
                  text: label,
                  letter: isJudge ? null : key,
                  scale: fontScale,
                  selected: selected.contains(key),
                  correct: showAnswer && reference.contains(key),
                  wrong:
                      showAnswer &&
                      selected.contains(key) &&
                      !reference.contains(key) &&
                      question.answer.isNotEmpty,
                  onTap: showAnswer ? null : () => onAnswer(key),
                ),
              ),
            if (isMulti && !showAnswer)
              FilledButton(
                onPressed: selected.isEmpty ? null : onConfirm,
                child: Text(isExam ? '确认选择' : '确认提交'),
              ),
          ] else ...[
            TextFormField(
              key: ValueKey('response-${question.id}'),
              initialValue: answer,
              onChanged: onAnswer,
              readOnly: showAnswer,
              minLines: 2,
              maxLines: 5,
              style: TextStyle(fontSize: 15 * fontScale),
              decoration: InputDecoration(
                labelText: isExam ? '作答' : '写下你的答案（可选）',
              ),
            ),
            if (!isExam && !showAnswer) ...[
              const SizedBox(height: 10),
              FilledButton.tonal(
                onPressed: onReveal,
                child: const Text('查看答案'),
              ),
            ],
          ],
          if (showAnswer && !explanationExpanded)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onShowExplanation,
                child: const Text('查看解析'),
              ),
            ),
          if (showAnswer && explanationExpanded) ...[
            const SizedBox(height: 8),
            explanation,
            if (grade == null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => onSelfGrade(false),
                        child: const Text('我答错了'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => onSelfGrade(true),
                        child: const Text('我答对了'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.option,
    required this.text,
    required this.letter,
    required this.scale,
    required this.selected,
    required this.correct,
    required this.wrong,
    required this.onTap,
  });

  final String option;
  final String text;
  final String? letter;
  final double scale;
  final bool selected;
  final bool correct;
  final bool wrong;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brush = BrushColors.of(context);
    final (ink, fill, border) = switch ((correct, wrong, selected)) {
      (true, _, _) => (brush.correct, brush.correctBg, brush.correctBorder),
      (_, true, _) => (brush.wrong, brush.wrongBg, brush.wrongBorder),
      (_, _, true) => (colors.primary, brush.selectedBg, colors.primary),
      _ => (colors.onSurfaceVariant, colors.surface, colors.outlineVariant),
    };
    return Semantics(
      selected: selected,
      label: correct
          ? '正确选项'
          : wrong
          ? '错误选项'
          : null,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('option-$option'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                if (letter != null) ...[
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Text(
                      letter!,
                      style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _ReadingMarkdown(
                      text,
                      size: (letter == null ? 17 : 15.5) * scale,
                    ),
                  ),
                ),
                if (correct || wrong) ...[
                  const SizedBox(width: 8),
                  Icon(
                    correct
                        ? Icons.check_circle_outline_rounded
                        : Icons.cancel_outlined,
                    color: ink,
                    size: 19,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BrushExplanation extends StatelessWidget {
  const BrushExplanation({
    required this.question,
    required this.fontScale,
    required this.addedToWrongBook,
    required this.loading,
    required this.needsKey,
    required this.isCurrent,
    required this.aiText,
    required this.error,
    required this.onExplain,
    required this.onSimilar,
    super.key,
  });

  final DeckQuestion question;
  final double fontScale;
  final bool addedToWrongBook;
  final bool loading;
  final bool needsKey;
  final bool isCurrent;
  final String? aiText;
  final String? error;
  final VoidCallback onExplain;
  final VoidCallback onSimilar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BrushCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('答案与解析', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _ReadingMarkdown(
            '**正确答案：** ${displayBrushAnswer(question.questionType, question.answer)}',
            size: 15 * fontScale,
          ),
          if (addedToWrongBook)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '已自动加入错题本',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: BrushColors.of(context).wrong,
                ),
              ),
            ),
          _ReadingMarkdown(
            question.analysis.trim().isEmpty
                ? '本题暂无解析，可点击下方让 AI 讲解'
                : question.analysis,
            size: 14.5 * fontScale,
            color: question.analysis.trim().isEmpty
                ? theme.colorScheme.onSurfaceVariant
                : null,
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton(
                onPressed: loading ? null : onExplain,
                child: const Text('AI 讲透这题'),
              ),
              OutlinedButton(
                onPressed: loading ? null : onSimilar,
                child: const Text('AI 出 3 道同类题'),
              ),
            ],
          ),
          if (loading)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(
                minHeight: 2,
                semanticsLabel: 'AI 正在处理',
              ),
            ),
          if (needsKey)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: BrushApiKeyNotice(scrollIntoView: isCurrent),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (aiText != null) ...[
            const SizedBox(height: 12),
            _ReadingMarkdown(aiText!, size: 15 * fontScale),
          ],
        ],
      ),
    );
  }
}

class _ReadingMarkdown extends StatelessWidget {
  const _ReadingMarkdown(
    this.data, {
    required this.size,
    this.weight,
    this.color,
  });
  final String data;
  final double size;
  final FontWeight? weight;
  final Color? color;

  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
    style: TextStyle(
      fontSize: size,
      height: 1.5,
      fontWeight: weight,
      color: color,
    ),
    child: SafeMathMarkdown(data),
  );
}

class _QuestionFigure extends ConsumerStatefulWidget {
  const _QuestionFigure({required this.path});
  final String path;

  @override
  ConsumerState<_QuestionFigure> createState() => _QuestionFigureState();
}

class _QuestionFigureState extends ConsumerState<_QuestionFigure> {
  late Future<Uint8List?> _bytes = ref
      .read(mediaStoreProvider)
      .readBytes(widget.path);

  @override
  void didUpdateWidget(covariant _QuestionFigure oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _bytes = ref.read(mediaStoreProvider).readBytes(widget.path);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (_, snapshot) {
      final bytes = snapshot.data;
      if (bytes == null) {
        return snapshot.connectionState == ConnectionState.done
            ? const Text('题目配图不可用')
            : const LinearProgressIndicator(minHeight: 2);
      }
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Image.memory(
          bytes,
          fit: BoxFit.contain,
          height: 190,
          semanticLabel: '题目配图',
          errorBuilder: (_, _, _) => const Text('题目配图不可用'),
        ),
      );
    },
  );
}
