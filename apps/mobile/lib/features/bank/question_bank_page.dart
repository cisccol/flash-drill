import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/database/app_database.dart';
import '../../core/database/category_repository.dart';
import '../../core/database/question_bank_repository.dart';
import '../../core/models/study_labels.dart';
import '../../core/network/gateway_client.dart';
import '../../core/network/gateway_dtos.dart';
import '../../core/review/recommendation_scorer.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../../core/widgets/study_badges.dart';
import 'bank_import_parser.dart';

enum _BankTab { questions, batches }

class QuestionBankPage extends ConsumerStatefulWidget {
  const QuestionBankPage({super.key});

  @override
  ConsumerState<QuestionBankPage> createState() => _QuestionBankPageState();
}

class _QuestionBankPageState extends ConsumerState<QuestionBankPage> {
  _BankTab _tab = _BankTab.questions;
  String? _sourceFilter;
  bool _importing = false;

  Future<void> _importFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json', 'xlsx'],
    );
    if (file == null) return;
    final bytes = await file.xFile.readAsBytes();
    if (bytes.isEmpty || !mounted) return;
    final ext = (file.extension ?? 'json').toLowerCase();
    final parser = ref.read(bankImportParserProvider);

    BankParseResult parsed;
    try {
      parsed = ext == 'xlsx'
          ? parser.parseExcelBytes(bytes)
          : parser.parseJsonText(utf8.decode(bytes, allowMalformed: true));
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('解析文件失败：$e')));
      return;
    }

    if (!mounted) return;
    var classifyMissingWithAi = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('确认导入题库：${file.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '成功识别 ${parsed.items.length} 道有效题目，跳过 ${parsed.errors.length} 条异常记录。',
                ),
                if (parsed.errors.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final err in parsed.errors.take(4))
                    Text(
                      '• $err',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(ctx).colorScheme.error,
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('缺少知识点时尝试用 AI 补全分类'),
                  subtitle: const Text('仅对未带知识点的题目分批调用网关'),
                  value: classifyMissingWithAi,
                  onChanged: (v) => setLocal(() => classifyMissingWithAi = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: parsed.items.isEmpty
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              child: Text('导入 ${parsed.items.length} 道题'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _importing = true);
    try {
      final items = List<ParsedBankQuestion>.from(parsed.items);
      String? classificationError;
      if (classifyMissingWithAi) {
        try {
          final untaggedIdx = <int>[
            for (var i = 0; i < items.length; i++)
              if (items[i].knowledgeTags.isEmpty) i,
          ];
          final client = untaggedIdx.isEmpty
              ? null
              : await resolveGatewayClient(ref);
          if (!mounted) return;
          if (client != null) {
            final existing = await ref
                .read(knowledgeRepositoryProvider)
                .listTags();
            final hintTags = existing.map((t) => t.name).take(60).toList();
            for (var offset = 0; offset < untaggedIdx.length; offset += 10) {
              final slice = untaggedIdx.skip(offset).take(10).toList();
              try {
                final resp = await client.classifyBank(
                  ClassifyRequest(
                    questions: [
                      for (final idx in slice)
                        BankClassificationItem(
                          stem: items[idx].stem,
                          stage: StudyStage.parse(items[idx].stage),
                          subject: items[idx].subject,
                          questionType: QuestionType.parse(
                            items[idx].questionType,
                          ),
                          difficulty: items[idx].difficulty,
                          options: items[idx].options,
                          answer: items[idx].answer,
                          analysis: items[idx].analysis,
                        ),
                    ],
                    existingTags: hintTags,
                  ),
                );
                for (final c in resp.classifications) {
                  if (c.index >= 0 && c.index < slice.length) {
                    final targetIdx = slice[c.index];
                    final old = items[targetIdx];
                    items[targetIdx] = ParsedBankQuestion(
                      stage: c.stage.wire,
                      subject: old.subject == 'other' ? c.subject : old.subject,
                      questionType: c.questionType.wire,
                      difficulty: c.difficulty,
                      stem: old.stem,
                      options: old.options,
                      answer: old.answer,
                      analysis: old.analysis,
                      knowledgeTags: c.knowledgeTags,
                    );
                  }
                }
              } on GatewayException catch (e) {
                classificationError ??= e.message;
              } on Object {
                classificationError ??= '暂时无法完成分类，请重试。';
              }
            }
          }
        } on GatewayException catch (e) {
          classificationError = e.message;
        }
      }

      if (!mounted) return;
      final knowledgeRepo = ref.read(knowledgeRepositoryProvider);
      final categoryRepo = ref.read(categoryRepositoryProvider);
      final bank = ref.read(questionBankRepositoryProvider);
      final importedCount = await ref.read(databaseProvider).transaction(() async {
        final existingNames = (await categoryRepo.listCategories())
            .map((category) => category.name)
            .toSet();
        final registeredNames = <String>{};
        final entries = <BankEntry>[];
        for (final item in items) {
          final name = item.subject.trim();
          final subject = existingNames.contains(name)
              ? name
              : legacySubjectName(name);
          if (registeredNames.add(subject)) await categoryRepo.ensureCategory(subject);
          final tagIds = <String>{};
          for (final tagName in item.knowledgeTags) {
            final tag = await knowledgeRepo.upsertTag(
              KnowledgeTagsCompanion.insert(
                stage: item.stage,
                subject: subject,
                name: tagName,
                normalizedName: tagName,
              ),
            );
            tagIds.add(tag.id);
          }
          entries.add(
            BankEntry(
              QuestionsCompanion.insert(
                sourceType: QuestionOrigin.imported.wire,
                stage: item.stage,
                subject: subject,
                questionType: item.questionType,
                difficulty: item.difficulty,
                stem: item.stem,
                optionsJson: Value(StudyLabels.encodeStringList(item.options)),
                answer: Value(item.answer),
                analysis: Value(item.analysis),
              ),
              tagIds: tagIds,
            ),
          );
        }

        await bank.importBatch(
          fileName: file.name,
          format: ext,
          entries: entries,
          failedCount: parsed.errors.length,
        );
        return entries.length;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            classificationError == null
                ? '已成功导入 $importedCount 道题到自有题库！'
                : '已导入 $importedCount 道题。AI 分类失败：$classificationError',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('暂时无法导入题库，请重试。')),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _editQuestion(Question q) async {
    final stemCtrl = TextEditingController(text: q.stem);
    final ansCtrl = TextEditingController(text: q.answer);
    final anaCtrl = TextEditingController(text: q.analysis);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('纠错 / 编辑题库题目'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: stemCtrl,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '题干'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ansCtrl,
                decoration: const InputDecoration(labelText: '答案'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: anaCtrl,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '解析'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保存纠错'),
          ),
        ],
      ),
    );
    final stem = stemCtrl.text.trim();
    final ans = ansCtrl.text.trim();
    final ana = anaCtrl.text.trim();
    stemCtrl.dispose();
    ansCtrl.dispose();
    anaCtrl.dispose();
    if (ok != true || stem.isEmpty) return;

    await ref
        .read(questionBankRepositoryProvider)
        .updateQuestion(
          q.id,
          QuestionsCompanion(
            stem: Value(stem),
            answer: Value(ans),
            analysis: Value(ana),
            qualityStatus: const Value('edited'),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final questionsAsync = ref.watch(bankQuestionsProvider);
    final batchesAsync = ref.watch(importBatchesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('题库与 AI 缓存管理'),
        actions: [
          FilledButton.tonalIcon(
            onPressed: _importing ? null : _importFile,
            icon: _importing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file_outlined, size: 18),
            label: const Text('导入题库'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: StudyList(
        children: [
          Card(
            color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '支持导入自有/授权的 Excel (.xlsx) 或 JSON 题库；刷题推荐时会自动优先使用「自有题库」，其次复用本地已缓存的「AI 变式 / AI 自测」题目，节省 API 额度。如发现 AI 题目有误，可直接纠错或删除。',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ),
          const SizedBox(height: 14),
          SegmentedButton<_BankTab>(
            segments: const [
              ButtonSegment(value: _BankTab.questions, label: Text('全部题目')),
              ButtonSegment(value: _BankTab.batches, label: Text('导入批次')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.single),
          ),
          const SizedBox(height: 12),
          if (_tab == _BankTab.questions) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('全部来源'),
                    selected: _sourceFilter == null,
                    onSelected: (_) => setState(() => _sourceFilter = null),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('自有题库'),
                    selected: _sourceFilter == 'imported',
                    onSelected: (_) =>
                        setState(() => _sourceFilter = 'imported'),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('AI 变式'),
                    selected: _sourceFilter == 'ai_variant',
                    onSelected: (_) =>
                        setState(() => _sourceFilter = 'ai_variant'),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('AI 期末自测'),
                    selected: _sourceFilter == 'ai_from_knowledge',
                    onSelected: (_) =>
                        setState(() => _sourceFilter = 'ai_from_knowledge'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ...questionsAsync.when(
              loading: () => const [Center(child: CircularProgressIndicator())],
              error: (_, _) => const [
                EmptyStudyState(icon: Icons.info_outline, label: '无法读取题库。'),
              ],
              data: (rows) {
                final list = _sourceFilter == null
                    ? rows
                    : rows
                          .where((q) => q.sourceType == _sourceFilter)
                          .toList();
                if (list.isEmpty) {
                  return const [
                    EmptyStudyState(
                      icon: Icons.inventory_2_outlined,
                      label: '当前条件下还没有题库题目，点右上角导入 Excel/JSON 或去刷题生成 AI 变式。',
                    ),
                  ];
                }
                return [
                  for (final q in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  StudyPill(
                                    label: StudyLabels.sourceTypeLabel(
                                      q.sourceType,
                                    ),
                                    background: q.sourceType == 'imported'
                                        ? theme.colorScheme.secondaryContainer
                                        : theme.colorScheme.primaryContainer,
                                    foreground: q.sourceType == 'imported'
                                        ? theme.colorScheme.onSecondaryContainer
                                        : theme.colorScheme.onPrimaryContainer,
                                  ),
                                  StudyPill(
                                    label: q.subject,
                                  ),
                                  StudyPill(
                                    label: StudyLabels.questionTypeLabel(
                                      q.questionType,
                                    ),
                                  ),
                                  StudyPill(label: '难度 ${q.difficulty}'),
                                  if (q.qualityStatus == 'edited')
                                    const StudyPill(label: '已人工校对'),
                                ],
                              ),
                              const SizedBox(height: 10),
                              SafeMathMarkdown(q.stem),
                              const SizedBox(height: 6),
                              DefaultTextStyle.merge(
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.secondary,
                                  fontWeight: FontWeight.w600,
                                ),
                                child: SafeMathMarkdown(
                                  '参考答案：${q.answer.isEmpty ? "（未填写）" : q.answer}',
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton.icon(
                                    onPressed: () => _editQuestion(q),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('纠错编辑'),
                                  ),
                                  TextButton.icon(
                                    onPressed: () async {
                                      await ref
                                          .read(questionBankRepositoryProvider)
                                          .deleteQuestion(q.id);
                                    },
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 16,
                                    ),
                                    label: const Text('删除'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ];
              },
            ),
          ] else ...[
            ...batchesAsync.when(
              loading: () => const [Center(child: CircularProgressIndicator())],
              error: (_, _) => const [
                EmptyStudyState(icon: Icons.info_outline, label: '无法读取导入记录。'),
              ],
              data: (batches) => batches.isEmpty
                  ? const [
                      EmptyStudyState(
                        icon: Icons.history_outlined,
                        label: '还没有导入过外部题库批次。',
                      ),
                    ]
                  : [
                      for (final b in batches)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            child: ListTile(
                              leading: const Icon(Icons.folder_zip_outlined),
                              title: Text(b.fileName),
                              subtitle: Text(
                                '格式 ${b.format.toUpperCase()} · 成功 ${b.importedCount} 题 · 跳过 ${b.failedCount} 条 · ${DateFormat('MM-dd HH:mm').format(b.createdAt.toLocal())}',
                              ),
                              trailing: TextButton(
                                onPressed: () async {
                                  final ok = await showStudyConfirmDialog(
                                    context,
                                    title: '回滚并删除该批次？',
                                    message: '将移除「${b.fileName}」导入的全部题目。',
                                    confirmLabel: '确认回滚',
                                    destructive: true,
                                  );
                                  if (!ok) return;
                                  await ref
                                      .read(questionBankRepositoryProvider)
                                      .rollbackBatch(b.id);
                                },
                                child: const Text('回滚删除'),
                              ),
                            ),
                          ),
                        ),
                    ],
            ),
          ],
        ],
      ),
    );
  }
}
