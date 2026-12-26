import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../core/import/exam_paper_parser.dart';
import '../../core/models/study_labels.dart';
import '../../core/network/gateway_settings.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../brush/brush_models.dart';
import '../brush/brush_ui.dart';
import 'question_editor.dart';

enum _ImportSource { file, text, photo }

class ImportDeckPage extends ConsumerStatefulWidget {
  const ImportDeckPage({this.deckId, super.key});
  final String? deckId;

  @override
  ConsumerState<ImportDeckPage> createState() => _ImportDeckPageState();
}

class _ImportDeckPageState extends ConsumerState<ImportDeckPage> {
  final _text = TextEditingController();
  final _title = TextEditingController();
  final _category = TextEditingController();
  final _photos = <Uint8List>[];
  ({String name, Uint8List bytes})? _file;
  _ImportSource _source = _ImportSource.file;
  List<ParsedExamQuestion>? _preview;
  List<String> _warnings = const [];
  bool _busy = false;
  bool _needsKey = false;
  String? _error;
  String? _suggestedTitle;

  @override
  void dispose() {
    _text.dispose();
    _title.dispose();
    _category.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _needsKey = false;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _needsKey = needsBrushApiKey(error);
        if (!_needsKey) _error = brushError(error, '暂时无法处理这份资料，请重试。');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<({String name, Uint8List bytes})?> _pickFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['docx', 'txt', 'md', 'xlsx', 'json'],
    );
    if (file == null) return null;
    return (name: file.name, bytes: await file.xFile.readAsBytes());
  }

  void _importFile({required bool ai}) => _run(() async {
    if (ai) {
      final settings = await ref.read(gatewaySettingsProvider).load();
      if (settings.mode != AiConnectionMode.directApi ||
          settings.directApiKey.trim().isEmpty) {
        throw missingDirectSettings;
      }
    }
    final file = ai ? _file ?? await _pickFile() : await _pickFile();
    if (file == null || !mounted) return;
    setState(() => _file = file);
    final parser = ref.read(examPaperParserProvider);
    final ExamParseResult result;
    if (ai) {
      final rawText = parser.extractFileText(
        fileName: file.name,
        bytes: file.bytes,
      );
      final parsed = await ref
          .read(deckAiServiceProvider)
          .extractQuestionsWithAi(rawText: rawText);
      result = ExamParseResult(questions: parsed);
    } else {
      result = parser.parseFileBytes(fileName: file.name, bytes: file.bytes);
    }
    if (mounted) _openPreview(result, fileName: file.name);
  });

  void _parseText({required bool ai}) => _run(() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final raw = _text.text.trim();
    if (!ai && raw.isEmpty) throw const FormatException('请先粘贴题库文字。');
    final result = ai
        ? ExamParseResult(
            questions: await ref
                .read(deckAiServiceProvider)
                .extractQuestionsWithAi(rawText: raw),
          )
        : ref.read(examPaperParserProvider).parsePlainText(raw);
    if (mounted) _openPreview(result);
  });

  void _takePhoto() => _run(() async {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 2000,
      imageQuality: 88,
    );
    if (photo == null) return;
    final bytes = await photo.readAsBytes();
    if (mounted && bytes.isNotEmpty) setState(() => _photos.add(bytes));
  });

  void _pickPhotos() => _run(() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    final images = <Uint8List>[];
    for (final photo in picked) {
      final bytes = await photo.xFile.readAsBytes();
      if (bytes.isNotEmpty) images.add(bytes);
    }
    if (mounted) setState(() => _photos.addAll(images));
  });

  void _parsePhotos() => _run(() async {
    final parsed = await ref
        .read(deckAiServiceProvider)
        .extractQuestionsWithAi(
          imagesBase64: [for (final photo in _photos) base64Encode(photo)],
        );
    if (mounted) _openPreview(ExamParseResult(questions: parsed));
  });

  void _openPreview(ExamParseResult result, {String? fileName}) {
    final suggestion =
        fileName?.replaceFirst(RegExp(r'\.[^.]+$'), '') ??
        '自定义题库 ${DateFormat('MM-dd').format(DateTime.now())}';
    if (_title.text.trim().isEmpty || _title.text == _suggestedTitle) {
      _title.text = suggestion;
      _suggestedTitle = suggestion;
    }
    setState(() {
      _warnings = result.warnings;
      _preview = result.questions.toList();
    });
  }

  Future<void> _edit(int index) async {
    final items = _preview!;
    final edit = await editDeckQuestion(context, question: items[index]);
    if (!mounted || _preview != items) return;
    if (edit?.question case final question?) {
      setState(() => items[index] = question);
    }
  }

  void _resetPreview() => setState(() {
    _preview = null;
    _error = null;
  });

  void _save({required bool start}) => _run(() async {
    final questions = List<ParsedExamQuestion>.of(_preview ?? const []);
    if (questions.isEmpty) return;
    final title = _title.text.trim();
    final category = _category.text.trim();
    final repo = ref.read(deckRepositoryProvider);
    final prefs = ref.read(studyPrefsProvider.notifier);
    final originalId = widget.deckId;
    if (originalId == null && title.isEmpty) {
      throw const FormatException('请填写题库名称。');
    }

    final String id;
    var startIndex = 0;
    if (originalId == null) {
      final deck = await repo.createDeckWithQuestions(
        title: title,
        category: category.isEmpty ? '默认题库' : category,
        questions: questions,
      );
      id = deck.id;
    } else {
      await ref.read(databaseProvider).transaction(() async {
        startIndex = (await repo.listDeckQuestions(originalId)).length;
        await repo.appendQuestionsToDeck(originalId, questions);
      });
      id = originalId;
    }

    var updatedActiveDeck = true;
    try {
      await prefs.updatePrefs((p) => p.copyWith(activeDeckId: id));
    } catch (_) {
      updatedActiveDeck = false;
    }
    if (!mounted) return;
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final location = BrushMode.sequential.location(
      deckId: id,
      startIndex: startIndex,
    );
    if (start) {
      router.pushReplacement(location);
    } else if (router.canPop()) {
      router.pop();
    } else {
      router.go('/');
    }
    if (!start || !updatedActiveDeck) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              updatedActiveDeck
                  ? '已导入 ${questions.length} 题'
                  : '已导入 ${questions.length} 题，当前题库切换失败',
            ),
            action: start
                ? null
                : SnackBarAction(
                    label: '立即开刷',
                    onPressed: () => router.push(location),
                  ),
          ),
        );
    }
  });

  @override
  Widget build(BuildContext context) {
    final items = _preview;
    final appTitle = items != null
        ? '核对题目'
        : widget.deckId == null
        ? '导入题库'
        : '导入更多题目';
    return PopScope(
      canPop: !_busy && items == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && items != null) _resetPreview();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(appTitle),
          leading: BackButton(
            onPressed: () {
              if (_busy) return;
              if (items != null) {
                _resetPreview();
              } else if (context.canPop()) {
                context.pop();
              } else {
                context.go('/');
              }
            },
          ),
        ),
        body: BrushWidth(
          child: items == null
              ? _sourceBody(context)
              : _previewBody(context, items),
        ),
        bottomNavigationBar: items == null
            ? null
            : _previewActions(items.length),
      ),
    );
  }

  Widget _sourceBody(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      key: const PageStorageKey('import-source'),
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 26),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        SegmentedButton<_ImportSource>(
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _ImportSource.file, label: Text('导入文件')),
            ButtonSegment(value: _ImportSource.text, label: Text('粘贴文本')),
            ButtonSegment(value: _ImportSource.photo, label: Text('拍照识题')),
          ],
          selected: {_source},
          onSelectionChanged: _busy
              ? null
              : (selection) => setState(() {
                  _source = selection.single;
                  _error = null;
                  _needsKey = false;
                }),
        ),
        const SizedBox(height: 14),
        if (_needsKey) ...[
          const BrushApiKeyNotice(),
          const SizedBox(height: 12),
        ],
        if (_error != null) ...[
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          const SizedBox(height: 10),
        ],
        if (_busy) ...[
          const LinearProgressIndicator(minHeight: 2, semanticsLabel: '正在识别'),
          const SizedBox(height: 10),
        ],
        switch (_source) {
          _ImportSource.file => _fileInput(theme),
          _ImportSource.text => _textInput(),
          _ImportSource.photo => _photoInput(),
        },
      ],
    );
  }

  Widget _fileInput(ThemeData theme) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Card(
        child: InkWell(
          onTap: _busy ? null : () => _importFile(ai: false),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
            child: Column(
              children: [
                Icon(
                  Icons.upload_file_outlined,
                  size: 34,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 9),
                Text(
                  _file?.name ?? '选择题库文件',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 5),
                Text(
                  'DOCX / TXT / MD / XLSX / JSON',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      if (_file != null)
        FilledButton(
          onPressed: _busy
              ? null
              : () => _run(() async {
                  final file = _file!;
                  _openPreview(
                    ref
                        .read(examPaperParserProvider)
                        .parseFileBytes(fileName: file.name, bytes: file.bytes),
                    fileName: file.name,
                  );
                }),
          child: const Text('本地极速解析'),
        ),
      TextButton(
        onPressed: _busy ? null : () => _importFile(ai: true),
        child: const Text('AI 智能拆题'),
      ),
    ],
  );

  Widget _textInput() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _text,
        enabled: !_busy,
        minLines: 7,
        maxLines: 12,
        decoration: const InputDecoration(
          hintText: '把试卷、题库文字直接粘贴到这里（支持选择题、判断题、简答题及文末参考答案）',
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _busy ? null : () => _parseText(ai: false),
        child: const Text('本地极速解析'),
      ),
      const SizedBox(height: 8),
      FilledButton.tonal(
        onPressed: _busy ? null : () => _parseText(ai: true),
        child: const Text('AI 智能拆题'),
      ),
    ],
  );

  Widget _photoInput() => BrushCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _takePhoto,
                icon: const Icon(Icons.photo_camera_outlined, size: 19),
                label: const Text('拍照'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _pickPhotos,
                icon: const Icon(Icons.photo_library_outlined, size: 19),
                label: const Text('相册'),
              ),
            ),
          ],
        ),
        if (_photos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, photo) in _photos.indexed)
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(
                          photo,
                          height: 83,
                          width: 83,
                          fit: BoxFit.cover,
                          cacheWidth: 200,
                          errorBuilder: (_, _, _) => const SizedBox.square(
                            dimension: 83,
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: 0,
                        child: IconButton.filledTonal(
                          visualDensity: VisualDensity.compact,
                          tooltip: '移除第 ${index + 1} 张图片',
                          icon: const Icon(Icons.close_rounded, size: 16),
                          onPressed: _busy
                              ? null
                              : () => setState(() => _photos.removeAt(index)),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _parsePhotos,
          child: const Text('AI 识图拆题'),
        ),
      ],
    ),
  );

  Widget _previewBody(BuildContext context, List<ParsedExamQuestion> items) {
    final theme = Theme.of(context);
    final counts = <String, int>{};
    for (final item in items) {
      counts.update(item.questionType, (value) => value + 1, ifAbsent: () => 1);
    }
    return ListView.separated(
      key: const PageStorageKey('import-preview'),
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 26),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: items.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, index) {
        if (index > 0) {
          return _PreviewQuestion(
            key: ObjectKey(items[index - 1]),
            index: index - 1,
            question: items[index - 1],
            onEdit: _busy ? null : () => _edit(index - 1),
            onDelete: _busy
                ? null
                : () => setState(() => items.removeAt(index - 1)),
          );
        }
        return BrushCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.deckId == null) ...[
                TextField(
                  enabled: !_busy,
                  controller: _title,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: '题库名称'),
                ),
                const SizedBox(height: 8),
                TextField(
                  enabled: !_busy,
                  controller: _category,
                  decoration: const InputDecoration(
                    labelText: '分组（可选）',
                    hintText: '默认题库',
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Text('共识别 ${items.length} 题', style: theme.textTheme.titleLarge),
              if (counts.isNotEmpty)
                Text(
                  [
                    for (final type in brushQuestionTypes)
                      if (counts[type.code] case final count?)
                        '${type.label.replaceFirst(RegExp(r'题$'), '')} $count',
                  ].join(' · '),
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              if (items.isEmpty) const Text('请返回更换输入，或尝试 AI 智能拆题。'),
              for (final warning in _warnings)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    warning,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _previewActions(int total) => BrushBottomBar(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_busy)
          const LinearProgressIndicator(minHeight: 2, semanticsLabel: '正在保存'),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: _busy ? null : _resetPreview,
                child: const Text('返回重新导入', textAlign: TextAlign.center),
              ),
            ),
            Expanded(
              child: OutlinedButton(
                onPressed: total == 0 || _busy
                    ? null
                    : () => _save(start: false),
                child: const Text('仅保存', textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: total == 0 || _busy
                    ? null
                    : () => _save(start: true),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                ),
                child: Text('确认导入并开刷\n（$total 题）', textAlign: TextAlign.center),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _PreviewQuestion extends StatelessWidget {
  const _PreviewQuestion({
    required this.index,
    required this.question,
    required this.onEdit,
    required this.onDelete,
    super.key,
  });
  final int index;
  final ParsedExamQuestion question;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BrushCard(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${index + 1}. ${brushTypeLabel(question.questionType)}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                tooltip: '编辑第 ${index + 1} 题',
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: onEdit,
              ),
              IconButton(
                tooltip: '删除第 ${index + 1} 题',
                icon: const Icon(Icons.delete_outline_rounded, size: 21),
                onPressed: onDelete,
              ),
            ],
          ),
          SafeMathMarkdown(question.stem),
          for (final (index, option) in question.options.indexed)
            SafeMathMarkdown('${StudyLabels.optionLetter(index)}. $option'),
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
              child: SafeMathMarkdown(
                '**答案：** ${displayBrushAnswer(question.questionType, question.answer)}',
              ),
            ),
          ),
          if (question.analysis.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            SafeMathMarkdown('**解析：** ${question.analysis}'),
          ],
        ],
      ),
    );
  }
}
