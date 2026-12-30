import 'package:flutter/widgets.dart';

/// A button label that gives way when the button is narrower than the words.
///
/// ForUI lays a button's content out in a `Row` that sizes its children to their
/// natural width, so a label longer than the button overflows rather than
/// shrinking — and a translated label is routinely longer than the English one
/// the layout was eyeballed against. Making the label flexible turns that into
/// an ellipsis, which is recoverable; the overflow stripe is not.
class ButtonLabel extends StatelessWidget {
  /// Text shown on the button.
  final String text;

  /// Optional override, for a button that colours its own label.
  final TextStyle? style;

  /// Shrinks short identifiers that must remain distinct, such as file formats.
  final bool scaleDown;

  /// Creates a flexible label for a ForUI button.
  const ButtonLabel(this.text, {super.key, this.style, this.scaleDown = false});

  @override
  Widget build(BuildContext context) => Flexible(
    child: scaleDown
        ? FittedBox(
            fit: .scaleDown,
            child: Text(text, maxLines: 1, style: style),
          )
        : Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: style),
  );
}
