import 'package:flutter/material.dart';

/// Universal adaptive text widget for long addresses and details.
///
/// - Automatically expands up to [maxVisibleLines] (default 2) so users can
///   read full text without ellipsis (`...`).
/// - If the text still exceeds [maxVisibleLines], locks its height to
///   [maxVisibleLines] and enables smooth vertical scrolling inside the box.
class AdaptiveScrollText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int maxVisibleLines;
  final TextAlign textAlign;

  const AdaptiveScrollText(
    this.text, {
    super.key,
    this.style,
    this.maxVisibleLines = 2,
    this.textAlign = TextAlign.start,
  });

  @override
  Widget build(BuildContext context) {
    final defaultStyle = DefaultTextStyle.of(context).style;
    final effectiveStyle = defaultStyle.merge(style);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth || constraints.maxWidth <= 0) {
          return Text(
            text,
            style: style,
            textAlign: textAlign,
            maxLines: maxVisibleLines,
            overflow: TextOverflow.ellipsis,
          );
        }

        final painter = TextPainter(
          text: TextSpan(text: text, style: effectiveStyle),
          textAlign: textAlign,
          textDirection: textDirection,
          textScaler: textScaler,
          maxLines: maxVisibleLines,
        )..layout(maxWidth: constraints.maxWidth);

        if (!painter.didExceedMaxLines) {
          return Text(
            text,
            style: style,
            textAlign: textAlign,
            softWrap: true,
          );
        }

        final fontSize = effectiveStyle.fontSize ?? 12.0;
        final lineHeight = fontSize * (effectiveStyle.height ?? 1.35);
        final maxHeight =
            (painter.height > 0 ? painter.height : lineHeight * maxVisibleLines) +
                2.0;

        return SizedBox(
          height: maxHeight,
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Text(
              text,
              style: style,
              textAlign: textAlign,
              softWrap: true,
            ),
          ),
        );
      },
    );
  }
}

