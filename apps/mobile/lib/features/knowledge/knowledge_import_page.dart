import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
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
import '../../core/widgets/safe_math_markdown.dart';
import '../../core/widgets/study_badges.dart';

class _DraftKnowledgeCard {
  _DraftKnowledgeCard({
    required this.name,
    required this.summary,
    required this.examWeight,
    this.parentName,
  });

  String name;
  String summary;
  int examWeight;
  String? parentName;
  bool selected = true;
}

class KnowledgeImportPage extends ConsumerStatefulWidget {
  const KnowledgeImportPage({super.key});

  @override
  ConsumerState<KnowledgeImportPage> createState() =>
      _KnowledgeImportPageState();
}

class _KnowledgeImportPageState extends ConsumerState<KnowledgeImportPage> {
  final _titleController = TextEditingController();
  final _subjectController = TextEditingController();
  final _outlineController = TextEditingController();

  String _stage = 'university';
  OutlineSourceType _sourceType = OutlineSourceType.pasteText;
  DateTime? _examDate;
  final List<(Uint8List bytes, String ext)> _outlineImages = [];
  List<_DraftKnowledgeCard> _draftCards = [];
  bool _extracting = false;
  bool _saving = false;
  String? _statusMessage;

  @override
  void dispose() {
    _titleController.dispose();
    _subjectController.dispose();
    _outlineController.dispose();
    super.dispose();
  }

  void _fillSampleOutline() {
    setState(() {
      _stage = 'university';
      _subjectController.text = '线性代数';
      _titleController.text = '线性代数期末复习核心重点';
      _sourceType = OutlineSourceType.markdown;
      _examDate = DateTime.now().add(const Duration(days: 10));
      _outlineController.text = r'''# 第一章 行列式与矩阵
- 矩阵的秩（核心必考）：通过初等行变换化为阶梯形矩阵，非零行数即为秩 $r(A)$；满秩矩阵可逆。
- 伴随矩阵与逆矩阵：满足 $AA^* = |A|E$，当 $|A| \neq 0$ 时 $A^{-1} = \frac{1}{|A|}A^*$。

# 第二章 线性方程组与特征值
- 基础解系与通解（核心必考）：齐次方程组 $Ax=0$ 基础解系含 $n - r(A)$ 个线性无关解向量；非齐次通解 = 特解 + 对应齐次通解。
- 特征值与相似对角化（高频）：由 $|\lambda E - A| = 0$ 求特征值；实对称矩阵必可正交相似对角化，不同特征值对应的特征向量正交。''';
    });
  }

  Future<void> _pickOutlineFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['md', 'txt', 'json'],
    );
    if (file == null) return;
    final bytes = await file.xFile.readAsBytes();
    if (bytes.isEmpty || !mounted) return;
    final content = utf8.decode(bytes, allowMalformed: true);
    final ext = (file.extension ?? 'txt').toLowerCase();
    setState(() {
      _outlineController.text = content;
      if (_titleController.text.trim().isEmpty) {
        _titleController.text = file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      }
      _sourceType = ext == 'md'
          ? OutlineSourceType.markdown
          : OutlineSourceType.txt;
    });
  }

  Future<void> _pickOutlineImages() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return;
    final loaded = <(Uint8List, String)>[];
    for (final file in files) {
      if (_outlineImages.length + loaded.length >= 5) break;
      final bytes = await file.xFile.readAsBytes();
      if (bytes.isNotEmpty) {
        loaded.add((bytes, file.extension ?? 'jpg'));
      }
    }
    if (loaded.isEmpty || !mounted) return;
    setState(() {
      _outlineImages.addAll(loaded);
      _sourceType = OutlineSourceType.imageOutline;
    });
  }

  Future<void> _extractWithAi() async {
    final subject = _subjectController.text.trim();
    final title = _titleController.text.trim().isEmpty
        ? '$subject 期末复习清单'
        : _titleController.text.trim();
    if (subject.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先填写课程或选择分类。')));
      return;
    }
    if (_sourceType == OutlineSourceType.imageOutline &&
        _outlineImages.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先上传 1~5 张重点清单图片。')));
      return;
    }
    if (_sourceType != OutlineSourceType.imageOutline &&
        _outlineController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先粘贴或导入复习大纲内容。')));
      return;
    }

    setState(() {
      _extracting = true;
      _statusMessage = null;
    });
    try {
      final client = await resolveGatewayClient(ref);
      if (!mounted) return;
      if (client == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请在「设置」接入 AI 模型，或点击「离线解析」。')),
        );
        return;
      }
      final existing = await ref.read(knowledgeRepositoryProvider).listTags();
      final response = await client.extractKnowledge(
        KnowledgeExtractRequest(
          stage: StudyStage.parse(_stage),
          subject: subject,
          materialTitle: title,
          sourceType: _sourceType,
          textContent: _outlineController.text.trim().isEmpty
              ? null
              : _outlineController.text.trim(),
          imagesBase64: _sourceType == OutlineSourceType.imageOutline
              ? [for (final img in _outlineImages) base64Encode(img.$1)]
              : const [],
          existingTags: existing
              .where((t) => t.subject == subject)
              .map((t) => t.name)
              .take(60)
              .toList(),
        ),
      );
      if (!mounted) return;
      setState(() {
        _titleController.text = title;
        _draftCards = [
          for (final tag in response.extractedTags)
            _DraftKnowledgeCard(
              name: tag.name,
              summary: tag.summary,
              examWeight: tag.examWeight,
              parentName: tag.parentName,
            ),
        ];
        _statusMessage =
            'AI 已拆解出 ${_draftCards.length} 条知识点（分段数 ${response.chunkCount}，模型 ${response.aiModelUsed}），勾选确认后即可保存。';
      });
    } on GatewayException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('AI 拆解失败：${e.message}')));
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('拆解出错：$e')));
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  void _extractOffline() {
    final text = _outlineController.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先粘贴大纲文本或导入 .md/.txt/.json 文件。')),
      );
      return;
    }
    final parsed = ref.read(bankImportParserProvider).parseOutlineOffline(text);
    setState(() {
      _draftCards = [
        for (final item in parsed)
          _DraftKnowledgeCard(
            name: item.name,
            summary: item.summary,
            examWeight: item.examWeight,
            parentName: item.parentName,
          ),
      ];
      _statusMessage = '已离线解析出 ${_draftCards.length} 条知识点，可调整权重后保存。';
    });
  }

  Future<void> _saveCourse() async {
    final chosen = _draftCards.where((c) => c.selected).toList();
    if (chosen.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请至少勾选 1 条知识点后再保存。')));
      return;
    }
    final subject = _subjectController.text.trim().isEmpty
        ? uncategorizedName
        : _subjectController.text.trim();
    final title = _titleController.text.trim().isEmpty
        ? '$subject 期末复习清单'
        : _titleController.text.trim();

    setState(() => _saving = true);
    try {
      final media = ref.read(mediaStoreProvider);
      final savedImagePaths = <String>[];
      for (final img in _outlineImages) {
        savedImagePaths.add(
          await media.saveImage(img.$1, bucket: 'outlines', extension: img.$2),
        );
      }

      if (!mounted) return;
      final repo = ref.read(knowledgeRepositoryProvider);
      final categories = ref.read(categoryRepositoryProvider);
      final material = await ref.read(databaseProvider).transaction(() async {
        final category = await categories.ensureCategory(subject);
        final material = await repo.createMaterial(
          StudyMaterialsCompanion.insert(
            stage: _stage,
            subject: category.name,
            title: title,
            sourceType: _sourceType.wire,
            rawContent: Value(
              _outlineController.text.trim().isEmpty
                  ? null
                  : _outlineController.text.trim(),
            ),
            imagePathsJson: Value(
              StudyLabels.encodeStringList(savedImagePaths),
            ),
            examDate: Value(_examDate?.toUtc()),
          ),
        );

        for (final card in chosen) {
          await repo.upsertTag(
            KnowledgeTagsCompanion.insert(
              materialId: Value(material.id),
              stage: _stage,
              subject: category.name,
              name: card.name,
              normalizedName: card.name,
              summary: Value(card.summary),
              examWeight: Value(card.examWeight),
            ),
          );
        }

        return material;
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已创建「$title」并导入 ${chosen.length} 条知识点！')),
      );
      context.pushReplacement('/knowledge/course/${material.id}');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('暂时无法保存课程，请重试。')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = ref.watch(userCategoriesProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('导入期末重点'),
        actions: [
          TextButton.icon(
            onPressed: _fillSampleOutline,
            icon: const Icon(Icons.auto_fix_high, size: 18),
            label: const Text('填入高校样例'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: StudyList(
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '课程信息',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _subjectController,
                    decoration: InputDecoration(
                      labelText: '课程或分类',
                      hintText: '选择已有分类，或输入新名称',
                      suffixIcon: categories.isEmpty
                          ? null
                          : PopupMenuButton<String>(
                              tooltip: '选用已有分类',
                              icon: const Icon(Icons.arrow_drop_down),
                              onSelected: (name) =>
                                  _subjectController.text = name,
                              itemBuilder: (_) => [
                                for (final category in categories)
                                  PopupMenuItem(
                                    value: category.name,
                                    child: Text(category.name),
                                  ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _titleController,
                    decoration: const InputDecoration(
                      labelText: '复习清单标题',
                      hintText: '例如：大一上线性代数期末划重点',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _examDate == null
                              ? '目标考试日期：未设置（可选）'
                              : '目标考试日期：${DateFormat('yyyy-MM-dd').format(_examDate!)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                            initialDate:
                                _examDate ??
                                DateTime.now().add(const Duration(days: 14)),
                          );
                          if (picked != null) {
                            setState(() => _examDate = picked);
                          }
                        },
                        icon: const Icon(Icons.calendar_today, size: 16),
                        label: const Text('选择考试日'),
                      ),
                    ],
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('学段（可选）', style: theme.textTheme.bodySmall),
                    children: [
                      DropdownButtonFormField<String>(
                        key: ValueKey('import_stage:$_stage'),
                        initialValue: _stage,
                        decoration: const InputDecoration(labelText: '学段'),
                        items: [
                          for (final stage in StudyLabels.stages)
                            DropdownMenuItem(
                              value: stage.code,
                              child: Text(stage.label),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => _stage = value);
                        },
                      ),
                    ],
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
                  Text(
                    '复习大纲',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pickOutlineFile,
                        icon: const Icon(Icons.description_outlined),
                        label: const Text('导入 .md / .txt / .json'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _pickOutlineImages,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text('上传重点图 (${_outlineImages.length}/5)'),
                      ),
                    ],
                  ),
                  if (_outlineImages.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < _outlineImages.length; i++)
                          Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.memory(
                                  _outlineImages[i].$1,
                                  width: 84,
                                  height: 84,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned(
                                top: 2,
                                right: 2,
                                child: CircleAvatar(
                                  radius: 11,
                                  backgroundColor: Colors.black54,
                                  child: IconButton(
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(
                                      Icons.close,
                                      size: 13,
                                      color: Colors.white,
                                    ),
                                    onPressed: () => setState(() {
                                      _outlineImages.removeAt(i);
                                      if (_outlineImages.isEmpty) {
                                        _sourceType =
                                            OutlineSourceType.pasteText;
                                      }
                                    }),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _outlineController,
                    maxLines: 7,
                    decoration: const InputDecoration(
                      labelText: '直接粘贴老师发的复习大纲、笔记或重点清单',
                      hintText: '支持 Markdown 列表或普通段落，例如：\n# 第一章 极限\n- 洛必达法则（必考）：适用于 0/0 或 ∞/∞ 未定式...',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: _extracting ? null : _extractWithAi,
                        icon: _extracting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.auto_awesome_rounded),
                        label: Text(_extracting ? 'AI 拆解中…' : 'AI 智能拆解知识点'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _extractOffline,
                        icon: const Icon(Icons.bolt_outlined),
                        label: const Text('离线直接解析'),
                      ),
                    ],
                  ),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _statusMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_draftCards.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '选择知识点 (${_draftCards.where((c) => c.selected).length}/${_draftCards.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                FilledButton.icon(
                  onPressed: _saving ? null : _saveCourse,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(_saving ? '保存中…' : '确认入库'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final card in _draftCards)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Checkbox(
                              value: card.selected,
                              onChanged: (v) =>
                                  setState(() => card.selected = v ?? false),
                            ),
                            Expanded(
                              child: Text(
                                card.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            DropdownButton<int>(
                              value: card.examWeight,
                              underline: const SizedBox.shrink(),
                              items: const [
                                DropdownMenuItem(value: 3, child: Text('核心必考')),
                                DropdownMenuItem(value: 2, child: Text('高频重点')),
                                DropdownMenuItem(value: 1, child: Text('基础了解')),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => card.examWeight = v);
                                }
                              },
                            ),
                          ],
                        ),
                        if (card.parentName != null &&
                            card.parentName!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(left: 12, bottom: 6),
                            child: StudyPill(label: card.parentName!),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: SafeMathMarkdown(card.summary),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _saving ? null : _saveCourse,
              icon: const Icon(Icons.save_alt_rounded),
              label: const Text('保存为课程知识清单'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
