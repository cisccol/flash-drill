import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/database/app_database.dart';
import '../../core/database/category_repository.dart';
import '../../core/models/study_labels.dart';
import '../../core/network/gateway_client.dart';
import '../../core/network/gateway_dtos.dart';
import '../../core/network/local_demo_gateway.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../mistakes/category_picker.dart';

class CaptureMistakePage extends ConsumerStatefulWidget {
  const CaptureMistakePage({this.mistakeId, super.key});
  final String? mistakeId;

  @override
  ConsumerState<CaptureMistakePage> createState() => _CaptureMistakePageState();
}

class _CaptureMistakePageState extends ConsumerState<CaptureMistakePage> {
  final _stemController = TextEditingController();
  final _answerController = TextEditingController();
  final _analysisController = TextEditingController();
  final _chapterController = TextEditingController();
  final _errorNoteController = TextEditingController();
  final _newTagController = TextEditingController();
  final List<TextEditingController> _optionControllers = [];

  String _stage = 'other';
  String? _categoryId;
  String? _suggestedCategory;
  String _questionType = 'short_answer';
  int _difficulty = 3;
  String? _errorReason;
  String _source = 'manual';
  bool _previewMath = false;
  bool _loading = false;
  bool _saving = false;
  bool _recognizing = false;
  String? _aiNote;

  Uint8List? _originalBytes;
  String? _originalExt;
  String? _savedOriginalPath;

  Uint8List? _figureBytes;
  String? _figureExt;
  String? _savedFigurePath;

  final Set<String> _selectedTagNames = {};
  final Map<String, Set<String>> _originalTagIds = {};
  final List<TextEditingController> _retiredOptionControllers = [];

  bool get _isEditing => widget.mistakeId != null;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < 4; i++) {
      _optionControllers.add(TextEditingController());
    }
    if (_isEditing) {
      _loadExisting();
    }
  }

  Future<void> _loadExisting() async {
    setState(() => _loading = true);
    try {
      final repo = ref.read(mistakeRepositoryProvider);
      final mistake = await repo.get(widget.mistakeId!);
      if (mistake == null || !mounted) return;
      final tags = await repo.tagsForMistake(mistake.id);
      if (!mounted) return;
      final categories = await ref
          .read(categoryRepositoryProvider)
          .listCategories();
      if (!mounted) return;
      final media = ref.read(mediaStoreProvider);
      Uint8List? origBytes;
      Uint8List? figBytes;
      if (mistake.originalImagePath != null) {
        origBytes = await media.readBytes(mistake.originalImagePath!);
      }
      if (mistake.figureImagePath != null) {
        figBytes = await media.readBytes(mistake.figureImagePath!);
      }

      if (!mounted) return;
      setState(() {
        _setOptions(StudyLabels.decodeStringList(mistake.optionsJson));
        _stage = mistake.stage;
        _categoryId = categories
            .where((c) => c.name == mistake.subject)
            .firstOrNull
            ?.id;
        if (_categoryId == null) _suggestedCategory = mistake.subject;
        _questionType = mistake.questionType;
        _difficulty = mistake.difficulty;
        _chapterController.text = mistake.chapterNote;
        _stemController.text = mistake.stem;
        _answerController.text = mistake.answer;
        _analysisController.text = mistake.analysis;
        _errorReason = mistake.errorReasonType;
        _errorNoteController.text = mistake.errorNote;
        _source = mistake.source;
        _savedOriginalPath = mistake.originalImagePath;
        _savedFigurePath = mistake.figureImagePath;
        _originalBytes = origBytes;
        _figureBytes = figBytes;
        _selectedTagNames
          ..clear()
          ..addAll(tags.map((t) => t.name));
        for (final tag in tags) {
          _originalTagIds.putIfAbsent(tag.name, () => {}).add(tag.id);
        }
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _stemController.dispose();
    _answerController.dispose();
    _analysisController.dispose();
    _chapterController.dispose();
    _errorNoteController.dispose();
    _newTagController.dispose();
    for (final c in [..._optionControllers, ..._retiredOptionControllers]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setOptions(List<String> options) {
    _retiredOptionControllers.addAll(_optionControllers);
    _optionControllers
      ..clear()
      ..addAll([
        for (final option in options.isEmpty ? List.filled(4, '') : options)
          TextEditingController(text: option),
      ]);
  }

  String _selectedCategory(List<UserCategory> categories) =>
      categories.where((c) => c.id == _categoryId).firstOrNull?.name ??
      _suggestedCategory ??
      categories.firstOrNull?.name ??
      uncategorizedName;

  Future<void> _createCategory() async {
    final category = await showCreateCategoryDialog(
      context,
      ref.read(categoryRepositoryProvider),
    );
    if (category != null && mounted) {
      setState(() {
        _categoryId = category.id;
        _suggestedCategory = category.name;
      });
    }
  }

  Future<void> _capturePhoto({required bool isFigure}) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      imageQuality: 82,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty || !mounted) return;
    setState(() {
      if (isFigure) {
        _figureBytes = bytes;
        _figureExt = 'jpg';
        _savedFigurePath = null;
      } else {
        _originalBytes = bytes;
        _originalExt = 'jpg';
        _savedOriginalPath = null;
        _source = 'camera';
      }
    });
  }

  Future<void> _pickImage({required bool isFigure}) async {
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null) return;
    final bytes = await file.xFile.readAsBytes();
    if (bytes.isEmpty || !mounted) return;
    final ext = file.extension ?? 'jpg';
    setState(() {
      if (isFigure) {
        _figureBytes = bytes;
        _figureExt = ext;
        _savedFigurePath = null;
      } else {
        _originalBytes = bytes;
        _originalExt = ext;
        _savedOriginalPath = null;
        if (_source == 'manual') _source = 'album';
      }
    });
  }

  Future<void> _runAiOcr() async {
    if (_originalBytes == null || _originalBytes!.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先上传或拍摄一张错题图片。')));
      return;
    }
    setState(() {
      _recognizing = true;
      _aiNote = null;
    });
    try {
      final client = await resolveGatewayClient(ref);
      if (client == null || !mounted) return;
      final categories = await ref
          .read(categoryRepositoryProvider)
          .listCategories();
      if (!mounted) return;
      final subject = _selectedCategory(categories);
      final image = _originalBytes;
      if (image == null) return;
      final existingTags = await ref
          .read(knowledgeRepositoryProvider)
          .listTags();
      final hintTags = existingTags
          .where((t) => t.subject == subject)
          .map((t) => t.name)
          .take(60)
          .toList();
      final response = await client.analyze(
        OcrRequest(
          imageBase64: base64Encode(image),
          stageHint: StudyStage.parse(_stage),
          subjectHint: subject == uncategorizedName ? null : subject,
          existingTags: hintTags,
        ),
      );
      if (!mounted) return;

      setState(() {
        _setOptions(response.options);
        _stage = response.stage.wire;
        if (_categoryId == null &&
            !_isEditing &&
            _suggestedCategory == null &&
            categories.isEmpty) {
          _suggestedCategory = legacySubjectName(response.subject);
        }
        _questionType = response.questionType.wire;
        _difficulty = response.difficulty;
        _stemController.text = response.stem;
        _answerController.text = response.answer;
        _analysisController.text = response.analysis;
        _selectedTagNames
          ..clear()
          ..addAll(response.knowledgeTags.map((t) => t.name));
        _originalTagIds.clear();
        if (kIsWeb && client is LocalDemoGatewayClient) {
          _aiNote = '当前为离线演示模式，已填入示例题目。连接 AI 网关后可识别原题图。';
        } else {
          _aiNote = response.confidenceNote.isNotEmpty
              ? response.confidenceNote
              : '已完成 AI 识别，请核对题干、公式与答案后保存。';
        }
        if (response.hasFigure) {
          _aiNote = '$_aiNote（检测到配图，建议保留原图或单独截取配图区域）';
        }
      });
    } on GatewayException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('AI 识图失败：${e.message}')));
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('AI 识图出错：$e')));
    } finally {
      if (mounted) setState(() => _recognizing = false);
    }
  }

  void _addCustomTag() {
    final name = _newTagController.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _selectedTagNames.add(name);
      _newTagController.clear();
    });
  }

  Future<void> _save() async {
    final stem = _stemController.text.trim();
    if (stem.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先填写或识别题干内容。')));
      return;
    }

    setState(() => _saving = true);
    try {
      final media = ref.read(mediaStoreProvider);
      var origPath = _savedOriginalPath;
      if (_originalBytes != null && origPath == null) {
        origPath = await media.saveImage(
          _originalBytes!,
          bucket: 'originals',
          extension: _originalExt ?? 'jpg',
        );
      }
      var figPath = _savedFigurePath;
      if (_figureBytes != null && figPath == null) {
        figPath = await media.saveImage(
          _figureBytes!,
          bucket: 'figures',
          extension: _figureExt ?? 'jpg',
        );
      }

      if (!mounted) return;
      final db = ref.read(databaseProvider);
      final categoryRepo = ref.read(categoryRepositoryProvider);
      final knowledgeRepo = ref.read(knowledgeRepositoryProvider);
      final mistakeRepo = ref.read(mistakeRepositoryProvider);
      await db.transaction(() async {
        final selectedSubject = _selectedCategory(
          await categoryRepo.listCategories(),
        );
        final subject = (await categoryRepo.ensureCategory(selectedSubject))
            .name;
        final tagIds = <String>{};
        for (final name in _selectedTagNames) {
          final trimmed = name.trim();
          if (trimmed.isEmpty) continue;
          final original = _originalTagIds[name];
          if (original != null) {
            tagIds.addAll(original);
            continue;
          }
          final tag = await knowledgeRepo.upsertTag(
            KnowledgeTagsCompanion.insert(
              stage: _stage,
              subject: subject,
              name: trimmed,
              normalizedName: trimmed,
            ),
          );
          tagIds.add(tag.id);
        }

        final options =
            (_questionType == 'single_choice' ||
                _questionType == 'multi_choice')
            ? _optionControllers
                  .map((c) => c.text.trim())
                  .where((s) => s.isNotEmpty)
                  .toList()
            : const <String>[];

        if (_isEditing) {
          await mistakeRepo.update(
            widget.mistakeId!,
            MistakesCompanion(
              stage: Value(_stage),
              subject: Value(subject),
              chapterNote: Value(_chapterController.text.trim()),
              questionType: Value(_questionType),
              difficulty: Value(_difficulty),
              stem: Value(stem),
              optionsJson: Value(StudyLabels.encodeStringList(options)),
              answer: Value(_answerController.text.trim()),
              analysis: Value(_analysisController.text.trim()),
              originalImagePath: Value(origPath),
              figureImagePath: Value(figPath),
              errorReasonType: Value(_errorReason),
              errorNote: Value(_errorNoteController.text.trim()),
            ),
            tagIds: tagIds,
          );
        } else {
          await mistakeRepo.create(
            MistakesCompanion.insert(
              stage: _stage,
              subject: subject,
              chapterNote: Value(_chapterController.text.trim()),
              questionType: _questionType,
              difficulty: _difficulty,
              stem: stem,
              optionsJson: Value(StudyLabels.encodeStringList(options)),
              answer: Value(_answerController.text.trim()),
              analysis: Value(_analysisController.text.trim()),
              originalImagePath: Value(origPath),
              figureImagePath: Value(figPath),
              errorReasonType: Value(_errorReason),
              errorNote: Value(_errorNoteController.text.trim()),
              source: Value(_source),
            ),
            tagIds: tagIds,
          );
        }
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_isEditing ? '错题修改已保存' : '已保存到错题本')),
      );
      context.pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('保存失败：$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(userCategoriesProvider).value ?? const [];
    final selected = _selectedCategory(categories);
    final names = {
      for (final category in categories) category.name,
      if (selected != uncategorizedName || categories.isEmpty) selected,
    };
    final canUseCamera =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final canSave = !_loading && !_saving && !_recognizing;
    final isChoice =
        _questionType == 'single_choice' || _questionType == 'multi_choice';

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑错题' : '录入错题'),
        actions: [
          FilledButton(
            onPressed: canSave ? _save : null,
            child: Text(_saving ? '保存中…' : '保存'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : StudyList(
              children: [
                Text('所属分类', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final name in names)
                      ChoiceChip(
                        label: Text(name),
                        selected: name == selected,
                        onSelected: (_) => setState(() {
                          _categoryId = categories
                              .where((c) => c.name == name)
                              .firstOrNull
                              ?.id;
                          _suggestedCategory = _categoryId == null
                              ? name
                              : null;
                        }),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 16),
                      label: const Text('新建分类'),
                      onPressed: _createCategory,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _CaptureSection(
                  children: [
                    Text(
                      '图片与 AI 识图',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (canUseCamera)
                          OutlinedButton.icon(
                            onPressed: _recognizing
                                ? null
                                : () => _capturePhoto(isFigure: false),
                            icon: const Icon(
                              Icons.camera_alt_outlined,
                              size: 18,
                            ),
                            label: const Text('拍照录题'),
                          ),
                        OutlinedButton(
                          onPressed: _recognizing
                              ? null
                              : () => _pickImage(isFigure: false),
                          child: Text(canUseCamera ? '选原题图' : '拍照 / 选原题图'),
                        ),
                        FilledButton.tonal(
                          onPressed: _recognizing ? null : _runAiOcr,
                          child: Text(_recognizing ? '识别中…' : 'AI 智能识别'),
                        ),
                        TextButton(
                          onPressed: _recognizing
                              ? null
                              : () => _pickImage(isFigure: true),
                          child: Text(_figureBytes == null ? '附配图' : '更换配图'),
                        ),
                      ],
                    ),
                    if (_originalBytes != null || _figureBytes != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          if (_originalBytes != null)
                            _ImageThumb(
                              bytes: _originalBytes!,
                              label: '原题图',
                              onClear: () => setState(() {
                                _originalBytes = null;
                                _savedOriginalPath = null;
                              }),
                            ),
                          if (_figureBytes != null)
                            _ImageThumb(
                              bytes: _figureBytes!,
                              label: '题目配图',
                              onClear: () => setState(() {
                                _figureBytes = null;
                                _savedFigurePath = null;
                              }),
                            ),
                        ],
                      ),
                    ],
                    if (_aiNote case final note?) ...[
                      const SizedBox(height: 8),
                      Text(note, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                _CaptureSection(
                  children: [
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '题干、答案与解析',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(value: false, label: Text('编辑')),
                            ButtonSegment(value: true, label: Text('预览公式')),
                          ],
                          selected: {_previewMath},
                          onSelectionChanged: (values) =>
                              setState(() => _previewMath = values.single),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_previewMath)
                      ..._previewFields(isChoice)
                    else
                      ..._editorFields(isChoice),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _errorNoteController,
                  minLines: 1,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: '一句话笔记（可选）'),
                ),
                const SizedBox(height: 12),
                Card(
                  child: ExpansionTile(
                    maintainState: true,
                    title: const Text('更多选项（题型、难度、标签、错因）'),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    children: _advancedFields(selected),
                  ),
                ),
              ],
            ),
    );
  }

  List<Widget> _editorFields(bool isChoice) => [
    TextField(
      controller: _stemController,
      minLines: 2,
      maxLines: 5,
      decoration: const InputDecoration(
        labelText: '题干',
        hintText: r'支持 Markdown 与 $公式$',
      ),
    ),
    if (isChoice) ...[
      const SizedBox(height: 10),
      for (final (index, controller) in _optionControllers.indexed)
        Padding(
          key: ObjectKey(controller),
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
            controller: controller,
            decoration: InputDecoration(
              labelText: '选项 ${StudyLabels.optionLetter(index)}',
              suffixIcon: _optionControllers.length <= 2
                  ? null
                  : IconButton(
                      tooltip: '移除选项',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => setState(() {
                        _retiredOptionControllers.add(
                          _optionControllers.removeAt(index),
                        );
                      }),
                    ),
            ),
          ),
        ),
      TextButton.icon(
        onPressed: _optionControllers.length >= 6
            ? null
            : () => setState(
                () => _optionControllers.add(TextEditingController()),
              ),
        icon: const Icon(Icons.add),
        label: const Text('增加选项'),
      ),
    ],
    const SizedBox(height: 10),
    TextField(
      controller: _answerController,
      decoration: InputDecoration(
        labelText: '参考答案',
        hintText: _questionType == 'judge'
            ? 'true（正确）或 false（错误）'
            : isChoice
            ? '例如：A 或 A,C'
            : null,
      ),
    ),
    const SizedBox(height: 10),
    TextField(
      controller: _analysisController,
      minLines: 1,
      maxLines: 5,
      decoration: const InputDecoration(labelText: '思路解析'),
    ),
  ];

  List<Widget> _previewFields(bool isChoice) {
    final options = isChoice
        ? _optionControllers
              .map((c) => c.text.trim())
              .where((text) => text.isNotEmpty)
              .toList()
        : const <String>[];
    return [
      SafeMathMarkdown(
        _stemController.text.trim().isEmpty ? '（暂无题干内容）' : _stemController.text,
      ),
      for (final (index, option) in options.indexed)
        SafeMathMarkdown('${StudyLabels.optionLetter(index)}. $option'),
      if (_answerController.text.trim().isNotEmpty) ...[
        const Divider(),
        const Text('参考答案'),
        SafeMathMarkdown(_answerController.text),
      ],
      if (_analysisController.text.trim().isNotEmpty) ...[
        const Divider(),
        const Text('思路解析'),
        SafeMathMarkdown(_analysisController.text),
      ],
    ];
  }

  List<Widget> _advancedFields(String category) {
    final tags = ref.watch(allTagsProvider).value ?? const [];
    final suggestedNames = {
      for (final tag in tags)
        if (tag.subject == category && !_selectedTagNames.contains(tag.name))
          tag.name,
    };

    return [
      Row(
        children: [
          Expanded(
            child: _optionField(
              label: '题型',
              value: _questionType,
              items: StudyLabels.questionTypes,
              onChanged: (value) => setState(() => _questionType = value),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonFormField<int>(
              isExpanded: true,
              key: ValueKey('difficulty:$_difficulty'),
              initialValue: _difficulty,
              decoration: const InputDecoration(labelText: '难度'),
              items: [
                for (var i = 1; i <= 5; i++)
                  DropdownMenuItem(value: i, child: Text('$i 级')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _difficulty = value);
              },
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _newTagController,
              decoration: const InputDecoration(labelText: '知识点标签'),
              onSubmitted: (_) => _addCustomTag(),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(onPressed: _addCustomTag, child: const Text('添加')),
        ],
      ),
      if (_selectedTagNames.isNotEmpty || suggestedNames.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final name in _selectedTagNames)
                InputChip(
                  label: Text(name),
                  onDeleted: () =>
                      setState(() => _selectedTagNames.remove(name)),
                ),
              for (final name in suggestedNames.take(15))
                ActionChip(
                  label: Text(name),
                  onPressed: () => setState(() => _selectedTagNames.add(name)),
                ),
            ],
          ),
        ),
      const SizedBox(height: 10),
      _optionField(
        label: '错因分类',
        value: _errorReason ?? '',
        items: [const StudyOption('', '未填写'), ...StudyLabels.errorReasons],
        onChanged: (value) =>
            setState(() => _errorReason = value.isEmpty ? null : value),
      ),
      const SizedBox(height: 10),
      _optionField(
        label: '学段（可选）',
        value: _stage,
        items: StudyLabels.stages,
        onChanged: (value) => setState(() => _stage = value),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _chapterController,
        decoration: const InputDecoration(labelText: '章节备注'),
      ),
    ];
  }

  Widget _optionField({
    required String label,
    required String value,
    required List<StudyOption> items,
    required ValueChanged<String> onChanged,
  }) => DropdownButtonFormField<String>(
    key: ValueKey('$label:$value'),
    isExpanded: true,
    initialValue: items.any((item) => item.code == value) ? value : null,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final item in items)
        DropdownMenuItem(
          value: item.code,
          child: Text(item.label, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (value) {
      if (value != null) onChanged(value);
    },
  );
}

class _CaptureSection extends StatelessWidget {
  const _CaptureSection({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
}

class _ImageThumb extends StatelessWidget {
  const _ImageThumb({
    required this.bytes,
    required this.label,
    required this.onClear,
  });

  final Uint8List bytes;
  final String label;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                bytes,
                width: 140,
                height: 100,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
        Positioned(
          top: 4,
          right: 4,
          child: CircleAvatar(
            radius: 13,
            backgroundColor: Colors.black54,
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.close, size: 15, color: Colors.white),
              onPressed: onClear,
            ),
          ),
        ),
      ],
    );
  }
}
