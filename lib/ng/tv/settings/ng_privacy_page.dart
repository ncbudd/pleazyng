import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey, rootBundle;

import '../../../i18n/strings.g.dart';
import '../kit/ng_kit_theme.dart';
import '../theme/ng_tokens.dart';
import 'ng_settings.dart';

/// Formatted S5 Obsidian Cinema Privacy Policy reader inside Settings > About.
/// Parses the bundled PRIVACY.md / PRIVACY.ko.md Markdown into crisp headings,
/// bold/code spans, bullet lists, and dividers with smooth D-pad scrolling.
class NgPrivacyPage extends StatefulWidget {
  const NgPrivacyPage({super.key});

  @override
  State<NgPrivacyPage> createState() => _NgPrivacyPageState();
}

class _NgPrivacyPageState extends State<NgPrivacyPage> {
  final ScrollController _scroll = ScrollController();
  late final Future<String> _notice;

  @override
  void initState() {
    super.initState();
    final asset = LocaleSettings.currentLocale.languageCode == 'ko' ? 'PRIVACY.ko.md' : 'PRIVACY.md';
    _notice = rootBundle.loadString(asset);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _step(double delta) {
    if (!_scroll.hasClients) return;
    final target = (_scroll.offset + delta).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(target, duration: const Duration(milliseconds: 160), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return NgSettingsPage(
      title: t.about.privacyPolicy,
      children: [
        FutureBuilder<String>(
          future: _notice,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'https://snape.tech/privacy/pleazyng/',
                  style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                ),
              );
            }
            final raw = snapshot.data;
            if (raw == null) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final blocks = parseNgMarkdownBlocks(raw);
            final maxHeight = (MediaQuery.sizeOf(context).height - 150).clamp(360.0, 900.0);
            return Focus(
              autofocus: true,
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  _step(110);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  _step(-110);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.pageDown) {
                  _step(320);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.pageUp) {
                  _step(-320);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Container(
                constraints: BoxConstraints(maxHeight: maxHeight),
                decoration: BoxDecoration(
                  color: tokens.panelSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tokens.hairline),
                ),
                child: RawScrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  radius: const Radius.circular(4),
                  thickness: 4,
                  thumbColor: tokens.accent.withValues(alpha: 0.45),
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(24, 22, 26, 26),
                    child: NgMarkdownColumn(blocks: blocks),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

enum NgMdBlockKind { h1, h2, h3, bullet, paragraph }

class NgMdBlock {
  const NgMdBlock(this.kind, this.text);
  final NgMdBlockKind kind;
  final String text;
}

/// Lightweight parser for bundled Markdown documents (headings, bullets,
/// wrapped paragraphs, and inline **bold** / `code` / [label](url)).
List<NgMdBlock> parseNgMarkdownBlocks(String raw) {
  final lines = raw.replaceAll('\r\n', '\n').split('\n');
  final blocks = <NgMdBlock>[];
  final para = StringBuffer();

  void flushPara() {
    final s = para.toString().trim();
    if (s.isNotEmpty) {
      blocks.add(NgMdBlock(NgMdBlockKind.paragraph, s));
    }
    para.clear();
  }

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) {
      flushPara();
      continue;
    }
    if (line.startsWith('### ')) {
      flushPara();
      blocks.add(NgMdBlock(NgMdBlockKind.h3, line.substring(4).trim()));
    } else if (line.startsWith('## ')) {
      flushPara();
      blocks.add(NgMdBlock(NgMdBlockKind.h2, line.substring(3).trim()));
    } else if (line.startsWith('# ')) {
      flushPara();
      blocks.add(NgMdBlock(NgMdBlockKind.h1, line.substring(2).trim()));
    } else if (line.startsWith('- ') || line.startsWith('* ')) {
      flushPara();
      blocks.add(NgMdBlock(NgMdBlockKind.bullet, line.substring(2).trim()));
    } else {
      if (para.isNotEmpty) para.write(' ');
      para.write(line);
    }
  }
  flushPara();
  return blocks;
}

class NgMarkdownColumn extends StatelessWidget {
  const NgMarkdownColumn({super.key, required this.blocks});

  final List<NgMdBlock> blocks;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bodyStyle = NgKit.text(14, 21, tokens.textSecondary, weight: FontWeight.w400);
    final boldStyle = NgKit.text(14, 21, tokens.textPrimary, weight: FontWeight.w600);
    final codeStyle = NgKit.text(13, 20, tokens.accent, weight: FontWeight.w500);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < blocks.length; i++) _buildBlock(blocks[i], i, tokens, bodyStyle, boldStyle, codeStyle),
      ],
    );
  }

  Widget _buildBlock(
    NgMdBlock block,
    int index,
    NgTokens tokens,
    TextStyle bodyStyle,
    TextStyle boldStyle,
    TextStyle codeStyle,
  ) {
    switch (block.kind) {
      case NgMdBlockKind.h1:
        return Padding(
          padding: EdgeInsets.only(top: index == 0 ? 0 : 18, bottom: 8),
          child: Text(block.text, style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700)),
        );
      case NgMdBlockKind.h2:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (index > 0) ...[
              const SizedBox(height: 16),
              Divider(height: 1, thickness: 1, color: tokens.hairline),
              const SizedBox(height: 14),
            ],
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(block.text, style: NgKit.text(16, 22, tokens.textPrimary, weight: FontWeight.w600)),
            ),
          ],
        );
      case NgMdBlockKind.h3:
        return Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 6),
          child: Text(block.text, style: NgKit.text(14.5, 20, tokens.textPrimary, weight: FontWeight.w600)),
        );
      case NgMdBlockKind.bullet:
        return Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 10),
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(color: tokens.textTertiary, shape: BoxShape.circle),
                ),
              ),
              Expanded(child: _inlineText(block.text, bodyStyle, boldStyle, codeStyle)),
            ],
          ),
        );
      case NgMdBlockKind.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _inlineText(block.text, bodyStyle, boldStyle, codeStyle),
        );
    }
  }

  Widget _inlineText(String text, TextStyle normal, TextStyle bold, TextStyle code) {
    // Strip markdown links [label](url) -> label (url) or label.
    final cleaned = text.replaceAllMapped(RegExp(r'\[([^\]]+)\]\(([^)]+)\)'), (m) => m.group(1)!);
    final spans = <InlineSpan>[];
    final tokenRe = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`)');
    var cursor = 0;
    for (final match in tokenRe.allMatches(cleaned)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: cleaned.substring(cursor, match.start), style: normal));
      }
      final tok = match.group(0)!;
      if (tok.startsWith('**') && tok.endsWith('**')) {
        spans.add(TextSpan(text: tok.substring(2, tok.length - 2), style: bold));
      } else if (tok.startsWith('`') && tok.endsWith('`')) {
        spans.add(TextSpan(text: tok.substring(1, tok.length - 1), style: code));
      }
      cursor = match.end;
    }
    if (cursor < cleaned.length) {
      spans.add(TextSpan(text: cleaned.substring(cursor), style: normal));
    }
    return Text.rich(TextSpan(children: spans));
  }
}
