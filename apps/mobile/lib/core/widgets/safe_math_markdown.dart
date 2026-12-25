import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;

/// Renders study Markdown locally. Each formula has its own readable fallback.
class SafeMathMarkdown extends StatefulWidget {
  const SafeMathMarkdown(this.data, {super.key});
  final String data;

  @override
  State<SafeMathMarkdown> createState() => _SafeMathMarkdownState();
}

class _SafeMathMarkdownState extends State<SafeMathMarkdown> {
  late List<md.Node> _nodes = _parse(widget.data);

  static List<md.Node> _parse(String data) => md.Document(
    blockSyntaxes: [const _DisplayMathSyntax()],
    inlineSyntaxes: [_InlineMathSyntax(display: true), _InlineMathSyntax()],
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parse(data);

  @override
  void didUpdateWidget(covariant SafeMathMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) _nodes = _parse(widget.data);
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final node in _nodes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _block(node, style, context),
          ),
      ],
    );
  }

  Widget _block(md.Node node, TextStyle style, BuildContext context) {
    if (node is! md.Element) return Text(node.textContent, style: style);
    final children = node.children ?? const <md.Node>[];
    final theme = Theme.of(context);
    switch (node.tag) {
      case 'display-math':
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: _formula(node.textContent, style, display: true),
        );
      case 'pre':
        return Container(
          padding: const EdgeInsets.all(12),
          color: theme.colorScheme.surfaceContainer,
          child: SelectableText(
            node.textContent.trimRight(),
            style: style.copyWith(fontFamily: 'monospace'),
          ),
        );
      case 'ul':
      case 'ol':
        final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        return Column(
          children: [
            for (final (index, item) in children.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.tag == 'ol' ? '${start + index}.  ' : '•  ',
                      style: style,
                    ),
                    Expanded(child: _block(item, style, context)),
                  ],
                ),
              ),
          ],
        );
      case 'blockquote':
        return Container(
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: theme.colorScheme.outline)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final child in children) _block(child, style, context),
            ],
          ),
        );
      case 'hr':
        return const Divider();
      case 'li':
        return _flow(children, style, context);
      case 'table':
      case 'thead':
      case 'tbody':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final child in children) _block(child, style, context),
          ],
        );
      case 'tr':
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final child in children)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: 6,
                  ),
                  child: _block(child, style, context),
                ),
              ),
          ],
        );
      default:
        final heading = switch (node.tag) {
          'h1' => theme.textTheme.headlineSmall,
          'h2' => theme.textTheme.titleLarge,
          'h3' || 'h4' || 'h5' || 'h6' => theme.textTheme.titleMedium,
          'th' => const TextStyle(fontWeight: FontWeight.bold),
          _ => null,
        };
        return _flow(children, style.merge(heading), context);
    }
  }

  Widget _flow(List<md.Node> nodes, TextStyle style, BuildContext context) {
    final widgets = <Widget>[];
    var spans = <InlineSpan>[];
    void flushText() {
      if (spans.isEmpty) return;
      widgets.add(Text.rich(TextSpan(style: style, children: spans)));
      spans = [];
    }

    for (final node in nodes) {
      if (_isInline(node)) {
        spans.add(_span(node, style, context));
      } else {
        flushText();
        widgets.add(_block(node, style, context));
      }
    }
    flushText();
    return widgets.length == 1
        ? widgets.single
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: widgets,
          );
  }

  bool _isInline(md.Node node) =>
      node is! md.Element ||
      !const {
        'ul',
        'ol',
        'p',
        'blockquote',
        'pre',
        'display-math',
      }.contains(node.tag);

  InlineSpan _span(md.Node node, TextStyle style, BuildContext context) {
    if (node is! md.Element) return TextSpan(text: node.textContent);
    switch (node.tag) {
      case 'inline-math':
      case 'display-math':
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: _formula(
            node.textContent,
            style,
            display: node.tag == 'display-math',
          ),
        );
      case 'img':
        return TextSpan(text: node.attributes['alt'] ?? '');
      case 'br':
        return const TextSpan(text: '\n');
    }
    final decoration = switch (node.tag) {
      'strong' => const TextStyle(fontWeight: FontWeight.bold),
      'em' => const TextStyle(fontStyle: FontStyle.italic),
      'del' => const TextStyle(decoration: TextDecoration.lineThrough),
      'code' => const TextStyle(fontFamily: 'monospace'),
      'a' => const TextStyle(decoration: TextDecoration.underline),
      _ => null,
    };
    final effective = style.merge(decoration);
    return TextSpan(
      style: effective,
      children: [
        for (final child in node.children ?? const <md.Node>[])
          _span(child, effective, context),
      ],
    );
  }

  Widget _formula(String latex, TextStyle style, {required bool display}) {
    Widget fallback() => Text(
      latex,
      key: const ValueKey('latex-fallback'),
      style: style.copyWith(fontFamily: 'monospace'),
    );
    try {
      return Math.tex(
        latex,
        textStyle: style,
        mathStyle: display ? MathStyle.display : MathStyle.text,
        onErrorFallback: (_) => fallback(),
      );
    } on Exception {
      return fallback();
    }
  }
}

class _InlineMathSyntax extends md.InlineSyntax {
  _InlineMathSyntax({this.display = false})
    : super(
        display
            ? r'\$\$((?:\\.|[^\\$])+?)\$\$'
            : r'\$(?!\$)((?:\\.|[^\\$\r\n])+?)\$(?![\d$])',
        startCharacter: 36,
      );

  final bool display;

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(
      md.Element.text(display ? 'display-math' : 'inline-math', match[1]!),
    );
    return true;
  }
}

class _DisplayMathSyntax extends md.BlockSyntax {
  const _DisplayMathSyntax();
  static final _delimiter = RegExp(r'^ {0,3}\$\$\s*$');
  static final _inline = RegExp(r'^ {0,3}\$\$(.+?)\$\$\s*$');

  @override
  RegExp get pattern => _delimiter;

  @override
  bool canParse(md.BlockParser parser) {
    if (_inline.hasMatch(parser.current.content)) return true;
    if (!_delimiter.hasMatch(parser.current.content)) return false;
    for (var offset = 1; parser.peek(offset) != null; offset++) {
      if (_delimiter.hasMatch(parser.peek(offset)!.content)) return true;
    }
    return false;
  }

  @override
  md.Node parse(md.BlockParser parser) {
    final single = _inline.firstMatch(parser.current.content);
    parser.advance();
    if (single != null) {
      return md.Element.text('display-math', single[1]!.trim());
    }
    final body = <String>[];
    while (!parser.isDone && !_delimiter.hasMatch(parser.current.content)) {
      body.add(parser.current.content);
      parser.advance();
    }
    if (!parser.isDone) parser.advance();
    return md.Element.text('display-math', body.join('\n').trim());
  }
}
