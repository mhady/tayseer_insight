import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/utils/announcer.dart';
import 'package:tayseer_insight/widgets/app_button.dart';

/// Accessible dialog shell used by every dialog in the app.
///
/// * Always has a [title], so the screen reader names the dialog.
/// * At normal text sizes the [actions] sit in the usual pinned button area.
/// * At large text sizes (more than 1.5x) pinned buttons plus the title can be
///   taller than the screen and overflow, so the actions move INTO the
///   scrolling content instead and everything stays reachable.
class AppAlertDialog extends StatelessWidget {
  const AppAlertDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
  });

  final String title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final inline = AppTheme.textScale(context) > 1.5;
    return AlertDialog(
      semanticLabel: title,
      title: Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 26)),
      scrollable: inline,
      content: inline
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                content,
                for (final a in actions)
                  Padding(padding: const EdgeInsets.only(top: 8), child: a),
              ],
            )
          : SingleChildScrollView(child: content),
      actionsAlignment: MainAxisAlignment.center,
      actionsOverflowAlignment: OverflowBarAlignment.center,
      actionsOverflowDirection: VerticalDirection.down,
      actionsOverflowButtonSpacing: 6,
      actions: inline ? null : actions,
    );
  }
}

/// Generic accessible dialog (see [AppAlertDialog]).
Future<T?> showAppDialog<T>(
  BuildContext context, {
  required String title,
  required Widget content,
  List<Widget> actions = const [],
  bool barrierDismissible = false,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (context) => AppAlertDialog(title: title, content: content, actions: actions),
  );
}

/// Dialog that shows long text (ayah, i'rab, tafseer, shawahed) with
/// Share / Copy / Close actions.
///
/// [source] is listened to, so text that finishes loading after the dialog
/// opened still appears. Copy confirms inline (and by announcement) instead of
/// opening a second dialog.
Future<void> showTextActionsDialog(
  BuildContext context, {
  required String title,
  required TextEditingController source,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _TextActionsDialog(title: title, source: source),
  );
}

/// Splits [text] into pieces a screen reader can take in one go: paragraphs
/// first, then sentences / quoted i'rab entries («...»), then words, each piece
/// at most [max] characters. Nothing is lost: the pieces read in order give the
/// whole text.
List<String> readingChunks(String text, {int max = 300}) {
  final chunks = <String>[];
  final paragraphs = text
      .split(RegExp(r'[\r\n]+'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty);
  for (final paragraph in paragraphs) {
    final pieces = paragraph
        .split(RegExp(r'(?<=[.!؟?:؛])\s+|\s+(?=«)'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);
    var current = '';
    void flush() {
      if (current.isNotEmpty) chunks.add(current);
      current = '';
    }

    for (final piece in pieces) {
      if (piece.length > max) {
        // One sentence longer than the limit: wrap it at spaces.
        flush();
        for (final word in piece.split(RegExp(r'\s+'))) {
          if (current.isNotEmpty && current.length + 1 + word.length > max) flush();
          current = current.isEmpty ? word : '$current $word';
        }
        flush();
      } else if (current.isNotEmpty && current.length + 1 + piece.length > max) {
        flush();
        current = piece;
      } else {
        current = current.isEmpty ? piece : '$current $piece';
      }
    }
    flush();
  }
  return chunks;
}

/// Long text as a column of short pieces, one screen-reader stop each. One big
/// block of a few thousand characters (an i'rab, the shawahed) was read with
/// gaps by TalkBack, and could not be navigated at all. The first piece takes
/// the reader's focus, so the text is read right after the dialog's title
/// instead of focus jumping to a button.
class ReadableText extends StatelessWidget {
  const ReadableText(this.text,
      {super.key, this.fontSize = 20, this.autofocus = true});

  final String text;
  final double fontSize;

  /// The first piece takes the reader's focus (a screen with several of these
  /// gives only one of them `true`).
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final chunks = readingChunks(text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < chunks.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: i == 0 && autofocus
                ? Focus(autofocus: true, child: _chunk(chunks[i]))
                : _chunk(chunks[i]),
          ),
      ],
    );
  }

  Widget _chunk(String s) => Text(
        s,
        style: TextStyle(
          color: AppColors.ink,
          fontWeight: FontWeight.bold,
          fontSize: fontSize,
        ),
      );
}

class _TextActionsDialog extends StatefulWidget {
  const _TextActionsDialog({required this.title, required this.source});
  final String title;
  final TextEditingController source;

  @override
  State<_TextActionsDialog> createState() => _TextActionsDialogState();
}

class _TextActionsDialogState extends State<_TextActionsDialog> {
  bool _copied = false;

  void _share() {
    final box = context.findRenderObject() as RenderBox?;
    SharePlus.instance.share(ShareParams(
      text: widget.source.text,
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.source.text));
    if (!mounted) return;
    setState(() => _copied = true);
    Announcer.say(context, 'تم النسخ');
  }

  @override
  Widget build(BuildContext context) {
    return AppAlertDialog(
      title: widget.title,
      content: ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.source,
        builder: (context, value, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ReadableText(value.text),
            if (_copied)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: const Text('تم النسخ',
                      style: TextStyle(
                          color: AppColors.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.bold)),
                ),
              ),
          ],
        ),
      ),
      actions: [
        AppButton(label: 'مشاركة', fontSize: 20, minHeight: 52, onPressed: _share),
        AppButton(label: 'نسخ', fontSize: 20, minHeight: 52, onPressed: _copy),
        AppButton(
          label: 'خروج',
          fontSize: 20,
          minHeight: 52,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
