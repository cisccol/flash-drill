import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/database/app_database.dart';
import '../../core/models/study_labels.dart';
import '../../core/network/gateway_client.dart';
import '../../core/network/gateway_dtos.dart';
import '../../core/network/local_demo_gateway.dart';
import '../../core/widgets/safe_math_markdown.dart';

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
  final _customSubjectController = TextEditingController();
  final _newTagController = TextEditingController();
  final List<TextEditingController> _optionControllers = [];

  String _stage = 'junior_high';
  String _subject = 'math';
  bool _useCustomSubject = false;
  String _questionType = 'single_choice';
  int _difficulty = 3;
  String _errorReason = 'concept';
  String _source = 'manual';
  bool _previewMath = false;
  bool _loading = false;
  bool _recognizing = false;
  String? _aiNote;

  Uint8List? _originalBytes;
  String? _originalExt;
  String? _savedOriginalPath;

  Uint8List? _figureBytes;
  String? _figureExt;
  String? _savedFigurePath;

  final Set<String> _selectedTagNames = {};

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
      final media = ref.read(mediaStoreProvider);
      Uint8List? origBytes;
      Uint8List? figBytes;
      if (mistake.originalImagePath != null) {
        origBytes = await media.readBytes(mistake.originalImagePath!);
      }
      if (mistake.figureImagePath != null) {
        figBytes = await media.readBytes(mistake.figureImagePath!);
      }

      final presetSubjects = StudyLabels.subjects.map((e) => e.code).toSet();
      final isCustom = !presetSubjects.contains(mistake.subject);

      final opts = StudyLabels.decodeStringList(mistake.optionsJson);
      for (final c in _optionControllers) {
        c.dispose();
      }
      _optionControllers.clear();
      if (opts.isEmpty) {
        for (var i = 0; i < 4; i++) {
          _optionControllers.add(TextEditingController());
        }
      } else {
        for (final opt in opts) {
          _optionControllers.add(TextEditingController(text: opt));
        }
      }

      if (!mounted) return;
      setState(() {
        _stage = mistake.stage;
        _useCustomSubject = isCustom;
        if (isCustom) {
          _subject = 'other';
          _customSubjectController.text = mistake.subject;
        } else {
          _subject = mistake.subject;
        }
        _questionType = mistake.questionType;
        _difficulty = mistake.difficulty;
        _chapterController.text = mistake.chapterNote;
        _stemController.text = mistake.stem;
        _answerController.text = mistake.answer;
        _analysisController.text = mistake.analysis;
        _errorReason = mistake.errorReasonType ?? 'concept';
        _errorNoteController.text = mistake.errorNote;
        _source = mistake.source;
        _savedOriginalPath = mistake.originalImagePath;
        _savedFigurePath = mistake.figureImagePath;
        _originalBytes = origBytes;
        _figureBytes = figBytes;
        _selectedTagNames
          ..clear()
          ..addAll(tags.map((t) => t.name));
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
    _customSubjectController.dispose();
    _newTagController.dispose();
    for (final c in _optionControllers) {
      c.dispose();
    }
    super.dispose();
  }

  String get _effectiveSubject {
    if (_useCustomSubject && _customSubjectController.text.trim().isNotEmpty) {
      return _customSubjectController.text.trim();
    }
    return _subject;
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
    if (bytes.isEmpty) return;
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先上传或拍摄一张错题图片。')));
      return;
    }
    final client = await resolveGatewayClient(ref);
    if (client == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在「设置」中配置 AI 网关地址和访问口令。')),
      );
      return;
    }

    setState(() {
      _recognizing = true;
      _aiNote = null;
    });
    try {
      final existingTags = await ref.read(knowledgeRepositoryProvider).listTags();
      final hintTags = existingTags
          .map((t) => t.name)
          .take(60)
          .toList();
      final response = await client.analyze(
        OcrRequest(
          imageBase64: base64Encode(_originalBytes!),
          stageHint: StudyStage.parse(_stage),
          subjectHint: _effectiveSubject,
          existingTags: hintTags,
        ),
      );
      if (!mounted) return;

      final presetSubjects = StudyLabels.subjects.map((e) => e.code).toSet();
      final isCustom = !presetSubjects.contains(response.subject);

      if (response.options.isNotEmpty) {
        for (final c in _optionControllers) {
          c.dispose();
        }
        _optionControllers.clear();
        for (final opt in response.options) {
          _optionControllers.add(TextEditingController(text: opt));
        }
      }

      setState(() {
        _stage = response.stage.wire;
        _useCustomSubject = isCustom;
        if (isCustom) {
          _subject = 'other';
          _customSubjectController.text = response.subject;
        } else {
          _subject = response.subject;
        }
        _questionType = response.questionType.wire;
        _difficulty = response.difficulty;
        _stemController.text = response.stem;
        _answerController.text = response.answer;
        _analysisController.text = response.analysis;
        _selectedTagNames
          ..clear()
          ..addAll(response.knowledgeTags.map((t) => t.name));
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('AI 识图失败：${e.message}')));
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('AI 识图出错：$e')));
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先填写或识别题干内容。')));
      return;
    }

    setState(() => _loading = true);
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

      final subject = _effectiveSubject;
      final knowledgeRepo = ref.read(knowledgeRepositoryProvider);
      final tagIds = <String>{};
      for (final name in _selectedTagNames) {
        final trimmed = name.trim();
        if (trimmed.isEmpty) continue;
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

      final options = (_questionType == 'single_choice' ||
              _questionType == 'multi_choice')
          ? _optionControllers
                .map((c) => c.text.trim())
                .where((s) => s.isNotEmpty)
                .toList()
          : const <String>[];

      final mistakeRepo = ref.read(mistakeRepositoryProvider);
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

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_isEditing ? '错题修改已保存' : '已保存到错题本')),
      );
      context.pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('保存失败：$e')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allTags = ref.watch(allTagsProvider).asData?.value ?? const [];
    final subjectTags = allTags
        .where((t) => t.subject == _effectiveSubject)
        .toList();
    final isChoice =
        _questionType == 'single_choice' || _questionType == 'multi_choice';

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑错题' : '录入错题'),
        actions: [
          FilledButton.icon(
            onPressed: _loading ? null : _save,
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('保存'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : StudyList(
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.photo_camera_outlined,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '原题图片与 AI 识图',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '上传裁剪好的单题照片，可保存原题图、单独附几何/函数配图，并一键用 AI 识别文字和公式。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            if (!kIsWeb)
                              FilledButton.tonalIcon(
                                onPressed: () => _capturePhoto(isFigure: false),
                                icon: const Icon(Icons.camera_alt_outlined),
                                label: const Text('拍照录题'),
                              ),
                            OutlinedButton.icon(
                              onPressed: () => _pickImage(isFigure: false),
                              icon: const Icon(
                                Icons.add_photo_alternate_outlined,
                              ),
                              label: Text(
                                kIsWeb
                                    ? '拍照 / 选原题图'
                                    : (_originalBytes == null
                                          ? '相册选原题图'
                                          : '更换原题图'),
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _pickImage(isFigure: true),
                              icon: const Icon(Icons.crop_outlined),
                              label: Text(
                                _figureBytes == null ? '附几何/图表配图' : '更换配图',
                              ),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: _recognizing ? null : _runAiOcr,
                              icon: _recognizing
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.auto_awesome_rounded),
                              label: Text(_recognizing ? '识别中…' : 'AI 智能识别'),
                            ),
                          ],
                        ),
                        if (_originalBytes != null || _figureBytes != null) ...[
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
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
                        if (_aiNote != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.secondaryContainer
                                  .withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.tips_and_updates_outlined,
                                  size: 18,
                                  color: theme.colorScheme.secondary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _aiNote!,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '基本信息与分类',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('stage:$_stage'),
                                initialValue: _stage,
                                decoration: const InputDecoration(labelText: '学段'),
                                items: [
                                  for (final item in StudyLabels.stages)
                                    DropdownMenuItem(
                                      value: item.code,
                                      child: Text(item.label),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _stage = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey(
                                  'subject:${_useCustomSubject ? "__custom__" : _subject}',
                                ),
                                initialValue: _useCustomSubject
                                    ? '__custom__'
                                    : _subject,
                                decoration: const InputDecoration(
                                  labelText: '学科 / 课程',
                                ),
                                items: [
                                  for (final item in StudyLabels.subjects)
                                    DropdownMenuItem(
                                      value: item.code,
                                      child: Text(item.label),
                                    ),
                                  const DropdownMenuItem(
                                    value: '__custom__',
                                    child: Text('自定义专业课名…'),
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v == null) return;
                                  setState(() {
                                    if (v == '__custom__') {
                                      _useCustomSubject = true;
                                    } else {
                                      _useCustomSubject = false;
                                      _subject = v;
                                    }
                                  });
                                },
                              ),
                            ),
                          ],
                        ),
                        if (_useCustomSubject) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: _customSubjectController,
                            decoration: const InputDecoration(
                              labelText: '输入课程名（如：高等数学上、数据结构、微观经济学）',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('qtype:$_questionType'),
                                initialValue: _questionType,
                                decoration: const InputDecoration(labelText: '题型'),
                                items: [
                                  for (final item in StudyLabels.questionTypes)
                                    DropdownMenuItem(
                                      value: item.code,
                                      child: Text(item.label),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _questionType = v);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<int>(
                                key: ValueKey('diff:$_difficulty'),
                                initialValue: _difficulty,
                                decoration: const InputDecoration(labelText: '难度'),
                                items: [
                                  for (var d = 1; d <= 5; d++)
                                    DropdownMenuItem(
                                      value: d,
                                      child: Text('难度 $d 级'),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _difficulty = v);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _chapterController,
                          decoration: const InputDecoration(
                            labelText: '学校章节 / 来源备注（可选）',
                            hintText: '例如：九年级上·二次函数 / 高数期末模拟卷',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '题干、答案与解析',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment(value: false, label: Text('编辑')),
                                ButtonSegment(value: true, label: Text('预览公式')),
                              ],
                              selected: {_previewMath},
                              onSelectionChanged: (s) =>
                                  setState(() => _previewMath = s.single),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (_previewMath) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '题干预览',
                                  style: theme.textTheme.labelMedium,
                                ),
                                const SizedBox(height: 6),
                                SafeMathMarkdown(
                                  _stemController.text.trim().isEmpty
                                      ? '（暂无题干内容）'
                                      : _stemController.text,
                                ),
                                if (_answerController.text.trim().isNotEmpty) ...[
                                  const Divider(height: 20),
                                  Text(
                                    '答案预览',
                                    style: theme.textTheme.labelMedium,
                                  ),
                                  const SizedBox(height: 6),
                                  SafeMathMarkdown(_answerController.text),
                                ],
                                if (_analysisController.text
                                    .trim()
                                    .isNotEmpty) ...[
                                  const Divider(height: 20),
                                  Text(
                                    '解析预览',
                                    style: theme.textTheme.labelMedium,
                                  ),
                                  const SizedBox(height: 6),
                                  SafeMathMarkdown(_analysisController.text),
                                ],
                              ],
                            ),
                          ),
                        ] else ...[
                          TextField(
                            controller: _stemController,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              labelText: '题干（支持 Markdown 与 \$...\$ 数学公式）',
                              hintText: r'例如：求函数 $y = x^2 - 4x + 5$ 的最小值。',
                            ),
                          ),
                          if (isChoice) ...[
                            const SizedBox(height: 14),
                            Text(
                              '选项内容',
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            for (var i = 0; i < _optionControllers.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: TextField(
                                  controller: _optionControllers[i],
                                  decoration: InputDecoration(
                                    labelText:
                                        '选项 ${StudyLabels.optionLetter(i)}',
                                    suffixIcon: _optionControllers.length > 2
                                        ? IconButton(
                                            icon: const Icon(
                                              Icons.remove_circle_outline,
                                            ),
                                            onPressed: () => setState(() {
                                              _optionControllers
                                                  .removeAt(i)
                                                  .dispose();
                                            }),
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                            TextButton.icon(
                              onPressed: _optionControllers.length >= 6
                                  ? null
                                  : () => setState(() {
                                      _optionControllers.add(
                                        TextEditingController(),
                                      );
                                    }),
                              icon: const Icon(Icons.add),
                              label: const Text('增加选项'),
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextField(
                            controller: _answerController,
                            decoration: InputDecoration(
                              labelText: '参考答案',
                              hintText: _questionType == 'judge'
                                  ? '填写 true（正确）或 false（错误）'
                                  : (isChoice ? '例如：A 或 A,C' : '填写最终答案（支持公式）'),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _analysisController,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              labelText: '思路解析（支持公式）',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '知识点与错因复盘',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _newTagController,
                                decoration: const InputDecoration(
                                  labelText: '添加知识点标签',
                                  hintText: '输入知识点后点添加',
                                ),
                                onSubmitted: (_) => _addCustomTag(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonal(
                              onPressed: _addCustomTag,
                              child: const Text('添加'),
                            ),
                          ],
                        ),
                        if (_selectedTagNames.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final name in _selectedTagNames)
                                InputChip(
                                  label: Text(name),
                                  onDeleted: () => setState(
                                    () => _selectedTagNames.remove(name),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (subjectTags.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            '复用已有知识点（推荐，避免标签重复）：',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final tag in subjectTags.take(15))
                                FilterChip(
                                  label: Text(tag.name),
                                  selected: _selectedTagNames.contains(tag.name),
                                  onSelected: (selected) => setState(() {
                                    if (selected) {
                                      _selectedTagNames.add(tag.name);
                                    } else {
                                      _selectedTagNames.remove(tag.name);
                                    }
                                  }),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),
                        Text(
                          '错因分类',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final reason in StudyLabels.errorReasons)
                              ChoiceChip(
                                label: Text(reason.label),
                                selected: _errorReason == reason.code,
                                onSelected: (_) =>
                                    setState(() => _errorReason = reason.code),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _errorNoteController,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: '我的错因反思（写给自己下次看）',
                            hintText: '例如：忘记检验判别式 Δ ≥ 0 / 审题漏看了非负权条件',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _loading ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_isEditing ? '保存修改' : '保存到错题本'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                ),
              ],
            ),
    );
  }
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
