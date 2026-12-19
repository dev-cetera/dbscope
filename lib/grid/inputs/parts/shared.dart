part of '../column_input.dart';

class _NullPlaceholder extends StatelessWidget {
  const _NullPlaceholder({this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final box = AppBevel(
      raised: false,
      color: palette.surface,
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
      child: Row(
        children: [
          Icon(Icons.block, size: 12.0, color: palette.mutedText),
          const SizedBox(width: 6.0),
          Expanded(
            child: Text(
              onTap != null ? 'NULL (click to enter value)' : 'NULL',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.mutedText,
                fontStyle: FontStyle.italic,
                fontSize: palette.bodyFontSize,
                fontFamily: palette.uiFontFamily,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return box;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: box,
      ),
    );
  }
}

class _ColumnBadge extends StatelessWidget {
  const _ColumnBadge({required this.label, required this.accent});
  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.0, vertical: 1.0),
      decoration: BoxDecoration(
        color: accent ? theme.colorScheme.errorContainer : palette.surfaceRaised,
        borderRadius: BorderRadius.circular(palette.cornerRadius),
        border: Border.all(
          color: accent ? theme.colorScheme.error.withValues(alpha: 0.45) : palette.border,
          width: 0.5,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: accent ? theme.colorScheme.onErrorContainer : palette.mutedText,
          fontSize: palette.smallFontSize - 1,
          fontWeight: accent ? FontWeight.w600 : FontWeight.w500,
          fontFamily: palette.uiFontFamily,
        ),
      ),
    );
  }
}

/// Compact inline action icon inside a field's trailing slot (e.g. "Now",
/// "Pick date", "Generate UUID", "Format JSON").
class _InputIconAction extends StatelessWidget {
  const _InputIconAction({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Semantics(
        container: true,
        button: true,
        label: tooltip,
        child: Tooltip(
          message: tooltip,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
              child: Icon(icon, size: 14.0, color: palette.mutedText),
            ),
          ),
        ),
      ),
    );
  }
}

class _NullButton extends StatelessWidget {
  const _NullButton({
    required this.isNull,
    required this.enabled,
    required this.onToggle,
  });
  final bool isNull;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: Semantics(
        container: true,
        button: true,
        enabled: enabled,
        toggled: isNull,
        child: GestureDetector(
          onTap: enabled ? onToggle : null,
          child: AppBevel(
            raised: !isNull,
            color: isNull ? palette.accent : palette.surface,
            padding: const EdgeInsets.symmetric(horizontal: 7.0, vertical: 2.0),
            child: Text(
              'NULL',
              style: TextStyle(
                color: isNull ? palette.onAccent : palette.text,
                fontSize: palette.smallFontSize,
                fontWeight: FontWeight.bold,
                fontFamily: palette.uiFontFamily,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared theme-aware frame around an interactive input child.
class _Field extends StatelessWidget {
  const _Field({
    required this.child,
    required this.enabled,
    this.padding = const EdgeInsets.symmetric(horizontal: 4.0, vertical: 1.0),
  });
  final Widget child;
  final bool enabled;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AppBevel(
      raised: false,
      color: enabled ? palette.field : palette.fieldDisabled,
      padding: padding,
      child: child,
    );
  }
}
