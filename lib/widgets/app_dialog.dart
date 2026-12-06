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
            // The message takes the reader's focus: right after the title is
            // announced TalkBack reads the text itself instead of jumping to a
            // button and skipping it.
            Focus(
              autofocus: true,
              child: Text(
                value.text,
                style: const TextStyle(
                  color: AppColors.ink,
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
            ),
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
