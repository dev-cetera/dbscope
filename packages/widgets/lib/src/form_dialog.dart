import 'package:flutter/material.dart';

import 'chrome.dart';
import 'palette.dart';

/// Shared scaffold for the app's modal dialogs.
///
/// Renders a structured desktop dialog instead of a padded Material 3
/// alert: a compact title bar (classic navy bevel bar in Win95, hairline
/// divided header with close button in flat themes), a tidy body area,
/// and a divided footer row for Cancel and the primary submit button.
///
/// Pass [onSubmit] = null to render the submit button as disabled (e.g.
/// when a required field is unset). Pass [submitLabel] = null to drop
/// the submit button entirely (useful for picker-style dialogs whose
/// only "submit" is a row tap inside the body).
class AppFormDialog extends StatelessWidget {
  const AppFormDialog({
    super.key,
    required this.title,
    required this.content,
    this.width = 460,
    this.height,
    this.scrollable = true,
    this.onSubmit,
    this.submitLabel = 'OK',
    this.submitIcon,
    this.cancelLabel = 'Cancel',
    this.extraActions = const [],
    this.destructive = false,
  });

  /// Dialog title text.
  final String title;

  /// Body of the dialog. Wrapped in a `SizedBox(width: [width])`. If
  /// [scrollable] is true (default), wrapped in `SingleChildScrollView`
  /// too; set false for bodies that already own their own scrolling.
  final Widget content;

  /// Fixed body width.
  final double width;

  /// Optional fixed body height. Use for pickers/lists that need a
  /// bounded scroll region; leave null for forms that should size to
  /// their content.
  final double? height;

  /// True (default): body is wrapped in `SingleChildScrollView`. Set to
  /// false when the body owns its own scrolling.
  final bool scrollable;

  /// Submit handler. When null the submit button renders disabled.
  /// Ignored when [submitLabel] is null.
  final VoidCallback? onSubmit;

  /// Submit button label. Set to null to drop the submit button.
  final String? submitLabel;

  /// Optional icon to show next to the submit label.
  final IconData? submitIcon;

  /// Cancel button label. Defaults to "Cancel".
  final String cancelLabel;

  /// Optional extra actions inserted between Cancel and Submit.
  final List<Widget> extraActions;

  /// Style the primary submit button with the theme's error colors.
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<AppPalette>();
    final isBevel = palette?.isBevel ?? false;
    final isDark = theme.brightness == Brightness.dark;
    final body = scrollable ? SingleChildScrollView(child: content) : content;

    final submitStyle =
        destructive
            ? FilledButton.styleFrom(
              foregroundColor: theme.colorScheme.onErrorContainer,
              backgroundColor: theme.colorScheme.errorContainer,
            )
            : null;
    final submitButton =
        submitLabel == null
            ? null
            : (submitIcon == null
                ? FilledButton(
                  style: submitStyle,
                  onPressed: onSubmit,
                  child: Text(submitLabel!),
                )
                : FilledButton.icon(
                  style: submitStyle,
                  onPressed: onSubmit,
                  icon: Icon(submitIcon, size: 15.0),
                  label: Text(submitLabel!),
                ));

    final surfaceBg =
        isBevel
            ? palette!.surface
            : (palette?.surfaceRaised ??
                theme.dialogTheme.backgroundColor ??
                theme.colorScheme.surface);
    final footerBg =
        isBevel
            ? palette!.surface
            : (palette?.surfaceRecessed ?? theme.colorScheme.surfaceContainer);
    final borderColor =
        isBevel
            ? palette!.borderStrong
            : (isDark
                ? (palette?.borderStrong ?? theme.colorScheme.outline)
                : (palette?.border ?? theme.dividerColor));
    final radius = isBevel ? 0.0 : ((palette?.cornerRadius ?? 4.0) + 2.0);

    final header =
        isBevel
            ? Container(
              height: 24.0,
              color: palette!.accent,
              padding: const EdgeInsets.symmetric(horizontal: 8.0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.onAccent,
                        fontFamily: palette.uiFontFamily,
                        fontSize: palette.bodyFontSize,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Icon(Icons.close, size: 14.0, color: palette.onAccent),
                  ),
                ],
              ),
            )
            : Container(
              padding: const EdgeInsets.fromLTRB(16.0, 10.0, 8.0, 10.0),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: palette?.border ?? theme.dividerColor)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          theme.dialogTheme.titleTextStyle ??
                          theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: Icon(
                      Icons.close,
                      size: 15.0,
                      color: palette?.mutedText ?? theme.hintColor,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            );

    final footer = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
      decoration: BoxDecoration(
        color: footerBg,
        border: Border(top: BorderSide(color: palette?.border ?? theme.dividerColor)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(cancelLabel),
          ),
          for (final action in extraActions) ...[
            const SizedBox(width: 8.0),
            action,
          ],
          if (submitButton != null) ...[
            const SizedBox(width: 8.0),
            submitButton,
          ],
        ],
      ),
    );

    final inner = SizedBox(
      width: width + 32.0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Flexible(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: SizedBox(width: width, height: height, child: body),
            ),
          ),
          footer,
        ],
      ),
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0.0,
      insetPadding: const EdgeInsets.all(24.0),
      child:
          isBevel && palette != null
              ? bevelBox(
                palette: palette,
                sunken: false,
                background: surfaceBg,
                child: inner,
              )
              : DecoratedBox(
                decoration: BoxDecoration(
                  color: surfaceBg,
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: borderColor),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.18),
                      blurRadius: 24.0,
                      offset: const Offset(0.0, 10.0),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: inner,
                ),
              ),
    );
  }
}
