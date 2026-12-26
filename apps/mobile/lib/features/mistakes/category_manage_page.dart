import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/database/category_repository.dart';
import 'category_picker.dart';

enum _CategoryAction { moveUp, moveDown, rename, delete }

class CategoryManagePage extends ConsumerStatefulWidget {
  const CategoryManagePage({super.key});

  @override
  ConsumerState<CategoryManagePage> createState() => _CategoryManagePageState();
}

class _CategoryManagePageState extends ConsumerState<CategoryManagePage> {
  bool _reordering = false;

  Future<void> _reorder(List<CategoryWithCount> rows, int from, int to) async {
    if (_reordering || from == to) return;
    final ids = rows.map((row) => row.category.id).toList();
    ids.insert(to, ids.removeAt(from));
    setState(() => _reordering = true);
    try {
      await ref.read(categoryRepositoryProvider).reorderCategories(ids);
    } catch (_) {
      if (mounted) _showError('暂时无法调整顺序，请重试。');
    } finally {
      if (mounted) setState(() => _reordering = false);
    }
  }

  void _showError(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _delete(
    CategoryWithCount row,
    List<CategoryWithCount> rows,
  ) async {
    final name = row.category.name;
    final destinations = {
      for (final other in rows)
        if (other.category.id != row.category.id) other.category.name,
      if (name != uncategorizedName) uncategorizedName,
    };
    String? destination = destinations.contains(uncategorizedName)
        ? uncategorizedName
        : destinations.firstOrNull;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('删除「$name」？'),
          content: row.hasItems
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '此分类有 ${row.mistakeCount} 道错题和 ${row.materialCount} 门课程。'
                      '请选择接收其中所有内容的分类。',
                    ),
                    const SizedBox(height: 16),
                    if (destinations.isEmpty)
                      const Text('请先新建一个分类接收这些内容。')
                    else
                      DropdownButtonFormField<String>(
                        initialValue: destination,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: '移动到'),
                        items: [
                          for (final option in destinations)
                            DropdownMenuItem(
                              value: option,
                              child: Text(option),
                            ),
                        ],
                        onChanged: (value) =>
                            setDialogState(() => destination = value),
                      ),
                  ],
                )
              : const Text('此分类为空。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: row.hasItems && destination == null
                  ? null
                  : () => Navigator.of(context).pop(true),
              child: const Text('删除'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref
          .read(categoryRepositoryProvider)
          .deleteCategory(
            row.category.id,
            fallbackName: destination ?? uncategorizedName,
          );
    } on ArgumentError catch (error) {
      if (mounted) _showError(error.message.toString());
    } catch (_) {
      if (mounted) _showError('暂时无法删除分类，请重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoryCountsProvider);
    final repository = ref.read(categoryRepositoryProvider);
    final useLongPress =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    return Scaffold(
      appBar: AppBar(title: const Text('管理分类')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: categories.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => const Center(child: Text('无法读取分类。')),
            data: (rows) => ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              buildDefaultDragHandles: false,
              header: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: () =>
                        showCreateCategoryDialog(context, repository),
                    icon: const Icon(Icons.add),
                    label: const Text('新建分类'),
                  ),
                ),
              ),
              footer: rows.isEmpty
                  ? const EmptyStudyState(
                      icon: Icons.folder_outlined,
                      label: '还没有分类。',
                    )
                  : null,
              itemCount: rows.length,
              onReorderItem: (from, to) => _reorder(rows, from, to),
              itemBuilder: (context, index) {
                final row = rows[index];
                final category = row.category;
                return Card(
                  key: ValueKey(category.id),
                  child: ListTile(
                    leading: useLongPress
                        ? ReorderableDelayedDragStartListener(
                            enabled: !_reordering,
                            index: index,
                            child: const _DragHandle(),
                          )
                        : ReorderableDragStartListener(
                            enabled: !_reordering,
                            index: index,
                            child: const _DragHandle(),
                          ),
                    title: Text(category.name),
                    subtitle: Text('${row.mistakeCount} 道错题'),
                    trailing: PopupMenuButton<_CategoryAction>(
                      tooltip: '操作 ${category.name}',
                      enabled: !_reordering,
                      onSelected: (action) async {
                        switch (action) {
                          case _CategoryAction.moveUp:
                            await _reorder(rows, index, index - 1);
                          case _CategoryAction.moveDown:
                            await _reorder(rows, index, index + 1);
                          case _CategoryAction.rename:
                            await showRenameCategoryDialog(
                              context,
                              repository,
                              category,
                            );
                          case _CategoryAction.delete:
                            await _delete(row, rows);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: _CategoryAction.moveUp,
                          enabled: index > 0,
                          child: const Text('上移'),
                        ),
                        PopupMenuItem(
                          value: _CategoryAction.moveDown,
                          enabled: index < rows.length - 1,
                          child: const Text('下移'),
                        ),
                        const PopupMenuItem(
                          value: _CategoryAction.rename,
                          child: Text('重命名'),
                        ),
                        const PopupMenuItem(
                          value: _CategoryAction.delete,
                          child: Text('删除'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) => const Tooltip(
    message: '拖动排序',
    triggerMode: TooltipTriggerMode.manual,
    child: SizedBox(width: 40, height: 44, child: Icon(Icons.drag_handle)),
  );
}
