import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/gateway_client.dart';

class BrushWidth extends StatelessWidget {
  const BrushWidth({
    required this.child,
    this.maxWidth = 680,
    this.heightFactor,
    super.key,
  });

  final Widget child;
  final double maxWidth;
  final double? heightFactor;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: heightFactor,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class BrushCard extends StatelessWidget {
  const BrushCard({
    required this.child,
    this.padding = const EdgeInsets.all(18),
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: padding, child: child),
  );
}

class BrushEmpty extends StatelessWidget {
  const BrushEmpty({
    required this.icon,
    required this.title,
    this.message,
    this.actions = const [],
    super.key,
  });

  final IconData icon;
  final String title;
  final String? message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Icon(icon, size: 30, color: theme.colorScheme.primary),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
            if (actions.isNotEmpty) ...[const SizedBox(height: 18), ...actions],
          ],
        ),
      ),
    );
  }
}

class BrushBottomBar extends StatelessWidget {
  const BrushBottomBar({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: BrushWidth(
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: child,
          ),
        ),
      ),
    );
  }
}

bool needsBrushApiKey(Object error) =>
    error is GatewayException &&
    (error.code == 'api_key_required' || error.code == 'missing_api_key');

String brushError(Object error, String fallback) => switch (error) {
  GatewayException(:final message) => message,
  FormatException(:final message) => message,
  _ => fallback,
};

class BrushApiKeyNotice extends StatefulWidget {
  const BrushApiKeyNotice({
    this.scrollIntoView = false,
    this.onOpenSettings,
    super.key,
  });

  final bool scrollIntoView;
  final VoidCallback? onOpenSettings;

  @override
  State<BrushApiKeyNotice> createState() => _BrushApiKeyNoticeState();
}

class _BrushApiKeyNoticeState extends State<BrushApiKeyNotice> {
  @override
  void initState() {
    super.initState();
    if (widget.scrollIntoView) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 180),
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('请先配置自己的 API Key，再使用这项 AI 功能。'),
            TextButton(
              onPressed:
                  widget.onOpenSettings ?? () => context.push('/settings'),
              child: const Text('去填写 API Key'),
            ),
          ],
        ),
      ),
    );
  }
}

void brushMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
