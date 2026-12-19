import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:widgets/widgets.dart';

import '../connection/registry.dart';
import '../tabs/tab_kind.dart';
import '../util/hover_state_mixin.dart';
import 'app_state.dart';
import 'shell_listenable.dart';

/// Horizontal desktop tab strip.
///
/// Flat themes render flush IDE-style tabs (thin 2 px top accent indicator,
/// hairline 1 px vertical dividers, active tab seamlessly merging into the
/// workspace below). Bevel mode keeps crisp square tabs. Supports pinning,
/// hover-only close button on inactive tabs, middle-click close, drag
/// reorder, and a right-click context menu.
class TabStrip extends StatelessWidget {
  const TabStrip({super.key});

  static const _height = 32.0;

  /// Recessed strip background matched to the active palette.
  static Color stripBgFor(AppPalette palette) {
    if (palette.isBevel) {
      return Color.alphaBlend(Colors.black.withValues(alpha: 0.08), palette.surface);
    }
    return palette.surfaceRecessed;
  }

  /// Inserted as `const` under the shell, so a parent rebuild skips it:
  /// it subscribes itself.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: shellListenable,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final state = AppState.instance;
    final registry = ConnectionRegistry.instance;
    final palette = AppPalette.of(context);
    return Container(
      height: _height,
      decoration: BoxDecoration(
        color: stripBgFor(palette),
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: state.tabs.isEmpty
                ? const SizedBox.shrink()
                : ReorderableListView.builder(
                    scrollDirection: Axis.horizontal,
                    buildDefaultDragHandles: false,
                    proxyDecorator: (child, index, animation) => Material(
                      color: Colors.transparent,
                      elevation: 4.0,
                      shadowColor: Colors.black.withValues(alpha: 0.35),
                      child: child,
                    ),
                    // onReorderItem's newIndex already accounts for the
                    // dragged tab's removal, so it's moveTab's target.
                    onReorderItem: state.moveTab,
                    itemCount: state.tabs.length,
                    itemBuilder: (_, i) {
                      final tab = state.tabs[i];
                      return ReorderableDragStartListener(
                        key: ValueKey(tab.id),
                        index: i,
                        child: _Tab(tab: tab, state: state),
                      );
                    },
                  ),
          ),
          _NewTabButton(
            enabled: registry.activeId != null,
            onTap: () => state.newQueryTab(registry.activeId!),
          ),
          const SizedBox(width: 4.0),
        ],
      ),
    );
  }
}

class _Tab extends StatefulWidget {
  const _Tab({required this.tab, required this.state});
  final TabModel tab;
  final AppState state;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> with HoverStateMixin {
  IconData _iconFor(TabModel tab) {
    return TabKindRegistry.instance.lookupForTab(tab)?.icon ?? Icons.code;
  }

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final state = widget.state;
    final tab = widget.tab;
    final tabIndex = state.tabs.indexWhere((other) => other.id == tab.id);
    final hasRight = tabIndex >= 0 && state.tabs.skip(tabIndex + 1).any((other) => !other.pinned);
    final hasLeft = tabIndex > 0 && state.tabs.take(tabIndex).any((other) => !other.pinned);
    final hasOthers = state.tabs.any(
      (other) => other.id != tab.id && !other.pinned,
    );

    final selected = await showAppContextMenu<String>(
      context: context,
      globalPosition: globalPosition,
      items: [
        const AppMenuEntry(value: 'close', label: 'Close', icon: Icons.close),
        AppMenuEntry(
          value: 'close_others',
          label: 'Close others',
          enabled: hasOthers,
        ),
        AppMenuEntry(
          value: 'close_right',
          label: 'Close tabs to the right',
          enabled: hasRight,
        ),
        AppMenuEntry(
          value: 'close_left',
          label: 'Close tabs to the left',
          enabled: hasLeft,
        ),
        const AppMenuEntry.divider(),
        AppMenuEntry(
          value: 'pin',
          label: tab.pinned ? 'Unpin tab' : 'Pin tab',
          icon: Icons.push_pin_outlined,
        ),
        const AppMenuEntry.divider(),
        const AppMenuEntry(
          value: 'copy_title',
          label: 'Copy title',
          icon: Icons.copy,
        ),
      ],
    );
    switch (selected) {
      case 'close':
        state.closeTab(tab.id);
      case 'close_others':
        state.closeOtherTabs(tab.id);
      case 'close_right':
        state.closeTabsToRight(tab.id);
      case 'close_left':
        state.closeTabsToLeft(tab.id);
      case 'pin':
        state.togglePin(tab.id);
      case 'copy_title':
        await Clipboard.setData(ClipboardData(text: tab.title));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isActive = widget.state.active?.id == widget.tab.id;
    final isPinned = widget.tab.pinned;
    final showClose = (isActive || isHovered) && !isPinned;

    final stripBg = TabStrip.stripBgFor(palette);
    final background = isActive ? palette.surface : (isHovered ? palette.rowHover : stripBg);
    final foreground = isActive ? palette.text : (isHovered ? palette.text : palette.mutedText);
    final accent = palette.accent;
    final isBevel = palette.isBevel;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setHovered(hovered: true),
      onExit: (_) => setHovered(hovered: false),
      child: Listener(
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse &&
              event.buttons == kMiddleMouseButton &&
              !isPinned) {
            widget.state.closeTab(widget.tab.id);
          }
        },
        child: Semantics(
          container: true,
          button: true,
          selected: isActive,
          // A pinned tab shows only its icon.
          label: isPinned ? widget.tab.title : null,
          child: GestureDetector(
            onTap: () => widget.state.selectTab(widget.tab.id),
            onSecondaryTapDown: (details) => _showContextMenu(context, details.globalPosition),
            child: Container(
              margin: isBevel ? const EdgeInsets.only(left: 2.0, top: 3.0) : EdgeInsets.zero,
              child: Material(
                color: background,
                textStyle: TextStyle(
                  color: foreground,
                  fontFamily: palette.uiFontFamily,
                  fontSize: palette.bodyFontSize,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: isBevel
                        ? Border(
                            top: BorderSide(
                              color: isActive ? palette.bevelHighlight : palette.border,
                            ),
                            left: BorderSide(
                              color: isActive ? palette.bevelHighlight : palette.border,
                            ),
                            right: BorderSide(
                              color: isActive ? palette.borderStrong : palette.border,
                            ),
                          )
                        : Border(
                            top: BorderSide(
                              color: isActive ? accent : Colors.transparent,
                              width: 2.0,
                            ),
                            right: BorderSide(
                              color: palette.border.withValues(alpha: isActive ? 1.0 : 0.75),
                            ),
                          ),
                  ),
                  child: IconTheme.merge(
                    data: IconThemeData(color: foreground, size: 13.0),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10.0),
                      child: ConstrainedBox(
                        constraints: isPinned
                            ? const BoxConstraints(
                                maxWidth: 44.0,
                                minWidth: 36.0,
                              )
                            : const BoxConstraints(
                                maxWidth: 220.0,
                                minWidth: 96.0,
                              ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isPinned ? Icons.push_pin : _iconFor(widget.tab),
                              color: isPinned ? accent : (isActive ? accent : foreground),
                            ),
                            if (!isPinned) ...[
                              const SizedBox(width: 6.0),
                              Flexible(
                                child: Text(
                                  widget.tab.title,
                                  style: TextStyle(
                                    color: foreground,
                                    fontWeight: isActive ? FontWeight.w500 : FontWeight.normal,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                ),
                              ),
                              const SizedBox(width: 6.0),
                              SizedBox(
                                width: 16.0,
                                height: 16.0,
                                child: showClose
                                    ? _CloseDot(
                                        color: foreground,
                                        onTap: () => widget.state.closeTab(
                                          widget.tab.id,
                                        ),
                                      )
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseDot extends StatefulWidget {
  const _CloseDot({required this.color, required this.onTap});
  final Color color;
  final VoidCallback onTap;

  @override
  State<_CloseDot> createState() => _CloseDotState();
}

class _CloseDotState extends State<_CloseDot> with HoverStateMixin {
  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setHovered(hovered: true),
      onExit: (_) => setHovered(hovered: false),
      child: Semantics(
        container: true,
        button: true,
        label: 'Close tab',
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            decoration: BoxDecoration(
              color: isHovered ? widget.color.withValues(alpha: 0.16) : Colors.transparent,
              borderRadius: BorderRadius.circular(palette.isBevel ? 0.0 : 3.0),
            ),
            child: Icon(Icons.close, size: 12.0, color: widget.color),
          ),
        ),
      ),
    );
  }
}

class _NewTabButton extends StatefulWidget {
  const _NewTabButton({required this.enabled, required this.onTap});
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_NewTabButton> createState() => _NewTabButtonState();
}

class _NewTabButtonState extends State<_NewTabButton> with HoverStateMixin {
  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Tooltip(
      message: 'New query (Cmd+T)',
      child: MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setHovered(hovered: true),
        onExit: (_) => setHovered(hovered: false),
        child: Semantics(
          container: true,
          button: true,
          enabled: widget.enabled,
          label: 'New query',
          child: GestureDetector(
            onTap: widget.enabled ? widget.onTap : null,
            child: Center(
              child: Container(
                width: 24.0,
                height: 24.0,
                margin: const EdgeInsets.symmetric(horizontal: 4.0),
                decoration: BoxDecoration(
                  color: isHovered && widget.enabled ? palette.rowHover : Colors.transparent,
                  borderRadius: BorderRadius.circular(palette.isBevel ? 0.0 : palette.cornerRadius),
                ),
                child: Icon(
                  Icons.add,
                  size: 15.0,
                  color: widget.enabled
                      ? palette.mutedText
                      : palette.mutedText.withValues(alpha: 0.4),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
