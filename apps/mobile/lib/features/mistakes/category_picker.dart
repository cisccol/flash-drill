import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../core/database/app_database.dart';
import '../../core/database/category_repository.dart';

Future<UserCategory?> showCreateCategoryDialog(
  BuildContext context,
  CategoryRepository repository,
) => showDialog<UserCategory>(
  context: context,
  builder: (_) =>
      _CategoryNameDialog(title: '新建分类', save: repository.createCategory),
);

Future<void> showRenameCategoryDialog(
  BuildContext context,
  CategoryRepository repository,
  UserCategory category,
) => showDialog<void>(
  context: context,
  builder: (_) => _CategoryNameDialog(
    title: '重命名分类',
    initialName: category.name,
    save: (name) async {
      await repository.renameCategory(category.id, name);
      return null;
    },
  ),
);

class _CategoryNameDialog extends StatefulWidget {
  const _CategoryNameDialog({
    required this.title,
    required this.save,
    this.initialName = '',
  });

  final String title;
  final Future<UserCategory?> Function(String) save;
  final String initialName;

  @override
  State<_CategoryNameDialog> createState() => _CategoryNameDialogState();
}

class _CategoryNameDialogState extends State<_CategoryNameDialog> {
  late final _name = TextEditingController(text: widget.initialName);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final category = await widget.save(_name.text);
      if (mounted) Navigator.of(context).pop(category);
    } on ArgumentError catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message.toString();
          _saving = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = '暂时无法保存分类，请重试。';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(widget.title),
      content: TextField(
        autofocus: true,
        controller: _name,
        enabled: !_saving,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _save(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(labelText: '分类名称', errorText: _error),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('保存'),
        ),
      ],
    ),
  );
}

Future<void> showMoveMistakeDialog(
  BuildContext context,
  WidgetRef ref,
  Mistake mistake,
) async {
  final repository = ref.read(categoryRepositoryProvider);
  try {
    final categories = await repository.listCategories();
    if (!context.mounted) return;
    final choice = await showDialog<({String? name})>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('移动分类'),
        children: [
          for (final category in categories)
            if (category.name != mistake.subject)
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.of(context).pop((name: category.name)),
                child: Text(category.name),
              ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop((name: null)),
            child: const Text('＋ 新建分类'),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    final name =
        choice.name ??
        (await showCreateCategoryDialog(context, repository))?.name;
    if (name == null || !context.mounted) return;
    await repository.moveMistakeToCategory(mistake.id, name);
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('暂时无法移动错题，请重试。')));
  }
}
