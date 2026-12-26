import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/import/exam_paper_parser.dart';
import '../../core/models/study_labels.dart';
import '../brush/brush_models.dart';
import 'deck_actions.dart';

typedef QuestionEdit = ({ParsedExamQuestion? question, bool delete});

Future<QuestionEdit?> editDeckQuestion(
  BuildContext context, {
  ParsedExamQuestion? question,
  bool canDelete = false,
}) => showDialog<QuestionEdit>(
  context: context,
  builder: (_) => _QuestionEditor(question: question, canDelete: canDelete),
);

class _QuestionEditor extends StatefulWidget {
  const _QuestionEditor({this.question, required this.canDelete});
  final ParsedExamQuestion? question;
  final bool canDelete;

  @override
  State<_QuestionEditor> createState() => _QuestionEditorState();
}

class _QuestionEditorState extends State<_QuestionEditor> {
  final _form = GlobalKey<FormState>();
  late String _type = widget.question?.questionType ?? 'single_choice';
  late final _stem = TextEditingController(text: widget.question?.stem);
  late final _options = TextEditingController(
    text: widget.question?.options.join('\n'),
  );
  late final _answer = TextEditingController(text: widget.question?.answer);
  late final _analysis = TextEditingController(text: widget.question?.analysis);

  @override
  void dispose() {
    _stem.dispose();
    _options.dispose();
    _answer.dispose();
    _analysis.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final question = const ExamPaperParser().normalizeQuestion(
      ParsedExamQuestion(
        questionType: _type,
        stem: _stem.text.trim(),
        options: _type == 'single_choice' || _type == 'multi_choice'
            ? _options.text
                  .split('\n')
                  .map((line) => line.trim())
                  .where((line) => line.isNotEmpty)
                  .toList()
            : const [],
        answer: _answer.text.trim(),
        analysis: _analysis.text.trim(),
        sectionTitle: widget.question?.sectionTitle ?? '',
      ),
    );
    if (question.stem.isEmpty) {
      _form.currentState!.validate();
      return;
    }
    context.pop<QuestionEdit>((question: question, delete: false));
  }

  Future<void> _delete() async {
    final confirmed = await confirmDeckAction(
      context,
      title: '删除这道题？',
      message: '这道题和对应的刷题记录将从题库中移除。',
      label: '删除',
    );
    if (confirmed && mounted) {
      context.pop<QuestionEdit>((question: null, delete: true));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.question == null ? '添加一题' : '编辑题目'),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: brushQuestionTypes.any((item) => item.code == _type)
                  ? _type
                  : 'short_answer',
              isExpanded: true,
              decoration: const InputDecoration(labelText: '题型'),
              items: [
                for (final type in brushQuestionTypes)
                  DropdownMenuItem(value: type.code, child: Text(type.label)),
              ],
              onChanged: (type) => setState(() => _type = type!),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _stem,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(labelText: '题干'),
              validator: (value) =>
                  const ExamPaperParser()
                      .normalizeQuestion(
                        ParsedExamQuestion(
                          stem: value ?? '',
                          questionType: _type,
                        ),
                      )
                      .stem
                      .isEmpty
                  ? '请填写题干'
                  : null,
            ),
            if (StudyLabels.isObjectiveType(_type) && _type != 'judge') ...[
              const SizedBox(height: 10),
              TextFormField(
                controller: _options,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(labelText: '选项（每行一个）'),
              ),
            ],
            const SizedBox(height: 10),
            TextFormField(
              controller: _answer,
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(
                labelText: '答案',
                hintText: switch (_type) {
                  'single_choice' => '例如 A',
                  'multi_choice' => '例如 A, C',
                  'judge' => '正确 / 错误',
                  _ => null,
                },
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _analysis,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(labelText: '解析'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      if (widget.canDelete)
        TextButton(
          onPressed: _delete,
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          child: const Text('删除题目'),
        ),
      TextButton(onPressed: () => context.pop(), child: const Text('取消')),
      FilledButton(onPressed: _save, child: const Text('保存题目')),
    ],
  );
}
