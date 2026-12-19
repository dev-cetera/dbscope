import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chrome.dart';
import 'field_name.dart';
import 'palette.dart';

/// One row in a [showSearchableMenu]. [searchKey] is the text matched
/// against the filter; [child] is what renders. [value] is what
/// [showSearchableMenu] returns on selection. A null [value] makes the
/// row unselectable (used for headers / unselectable groupings).
class SearchableMenuItem<T> {
  const SearchableMenuItem({
    required this.value,
    required this.searchKey,
    required this.child,
    this.enabled = true,
    this.onSecondary,
    this.secondaryIcon,
    this.secondaryTooltip,
  }) : isDivider = false;

  /// Hairline divider shown only when the filter is empty.
  const SearchableMenuItem.divider()
    : value = null,
      searchKey = '',
      child = const SizedBox.shrink(),
      enabled = false,
      onSecondary = null,
      secondaryIcon = null,
      secondaryTooltip = null,
      isDivider = true;

  final T? value;
  final String searchKey;
  final Widget child;
  final bool enabled;
  final bool isDivider;

  /// Optional inline secondary action. When non-null, a trailing
  /// [secondaryIcon] is rendered to the right of [child]; clicking it
  /// runs [onSecondary] and closes the popup without selecting the
  /// row. Use for per-row destructive affordances (delete, etc.) that
  /// don't need their own row.
  final VoidCallback? onSecondary;
  final IconData? secondaryIcon;
  final String? secondaryTooltip;
}

/// Opens a desktop popup anchored at [position] (in global coordinates)
/// with a compact search filter at the top and matching [items] below.
/// Type-to-narrow; mouse hover and Up/Down move the highlight; Enter
/// selects; Escape cancels. Returns the [SearchableMenuItem.value] of
/// the chosen row, or null when dismissed.
Future<T?> showSearchableMenu<T>({
  required BuildContext context,
  required Offset position,
  required List<SearchableMenuItem<T>> items,
  String hint = 'Filter...',
  String emptyLabel = 'No matches',
  double width = 300,
  double maxHeight = 360,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (overlay == null) return null;
  final localPos = overlay.globalToLocal(position);
  final screen = overlay.size;
  const margin = 8.0;
  final maxX = (screen.width - width - margin).clamp(margin, screen.width);
  final maxY = (screen.height - maxHeight - margin).clamp(margin, screen.height);
  final x = localPos.dx.clamp(margin, maxX);
  final y = localPos.dy.clamp(margin, maxY);
  return showGeneralDialog<T>(
    context: context,
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder:
        (_, _, _) => _SearchablePopup<T>(
          anchor: Offset(x, y),
          items: items,
          hint: hint,
          emptyLabel: emptyLabel,
          width: width,
          maxHeight: maxHeight,
        ),
  );
}

class _SearchablePopup<T> extends StatefulWidget {
  const _SearchablePopup({
    required this.anchor,
    required this.items,
    required this.hint,
    required this.emptyLabel,
    required this.width,
    required this.maxHeight,
  });
  final Offset anchor;
  final List<SearchableMenuItem<T>> items;
  final String hint;
  final String emptyLabel;
  final double width;
  final double maxHeight;

  @override
  State<_SearchablePopup<T>> createState() => _SearchablePopupState<T>();
}

class _SearchablePopupState<T> extends State<_SearchablePopup<T>> {
  final _filterController = TextEditingController();
  final _filterFocus = FocusNode();
  final _scrollController = ScrollController();
  var _filter = '';
  var _highlight = -1;

  static const _kEstimatedRowHeight = 28.0;

  @override
  void initState() {
    super.initState();
    _highlight = _firstSelectable(_matches);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _filterFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _filterController.dispose();
    _filterFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  static int _firstSelectable<T>(List<SearchableMenuItem<T>> items) {
    for (var i = 0; i < items.length; i++) {
      if (!items[i].isDivider && items[i].value != null && items[i].enabled) return i;
    }
    return -1;
  }

  List<SearchableMenuItem<T>> get _matches {
    if (_filter.isEmpty) return widget.items;
    final filterText = _filter.toLowerCase();
    return widget.items
        .where((e) => !e.isDivider && e.searchKey.toLowerCase().contains(filterText))
        .toList();
  }

  void _moveHighlight(int delta) {
    final matches = _matches;
    final selectable = <int>[
      for (var i = 0; i < matches.length; i++)
        if (!matches[i].isDivider && matches[i].value != null && matches[i].enabled) i,
    ];
    if (selectable.isEmpty) return;
    final currentIndexInSelectable = selectable.indexOf(_highlight);
    final next =
        currentIndexInSelectable < 0
            ? 0
            : (currentIndexInSelectable + delta).clamp(
              0,
              selectable.length - 1,
            );
    final nextIndex = selectable[next];
    setState(() => _highlight = nextIndex);
    if (_scrollController.hasClients) {
      final top = nextIndex * _kEstimatedRowHeight;
      final bottom = top + _kEstimatedRowHeight;
      final pos = _scrollController.position;
      if (top < pos.pixels) {
        _scrollController.jumpTo(top.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      } else if (bottom > pos.pixels + pos.viewportDimension) {
        _scrollController.jumpTo(
          (bottom - pos.viewportDimension).clamp(pos.minScrollExtent, pos.maxScrollExtent),
        );
      }
    }
  }

  void _selectHighlight() {
    final matches = _matches;
    if (_highlight < 0 || _highlight >= matches.length) return;
    final picked = matches[_highlight];
    if (picked.isDivider || picked.value == null || !picked.enabled) return;
    Navigator.of(context).pop<T>(picked.value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final matches = _matches;
    final outerRadius = palette.isBevel ? 0.0 : (palette.cornerRadius + 1.0).clamp(3.0, 6.0);
    final itemRadius = palette.isBevel ? 0.0 : (palette.cornerRadius - 1.0).clamp(2.0, 4.0);
    final highlightBg =
        palette.isBevel ? palette.accent : (isDark ? palette.accentSoft : palette.rowSelected);
    final highlightFg = palette.isBevel ? palette.onAccent : (isDark ? Colors.white : palette.text);

    final inner = SizedBox(
      width: widget.width,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.maxHeight),
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => _moveHighlight(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => _moveHighlight(-1),
            const SingleActivator(LogicalKeyboardKey.enter): _selectHighlight,
            const SingleActivator(LogicalKeyboardKey.numpadEnter): _selectHighlight,
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6.0, 6.0, 6.0, 5.0),
                child: FieldName(
                  widget.hint,
                  child: TextField(
                    controller: _filterController,
                    focusNode: _filterFocus,
                    style: palette.bodyText,
                    decoration: InputDecoration(
                      hintText: widget.hint,
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 14.0),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 26.0,
                        minHeight: 26.0,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 6.0,
                      ),
                    ),
                    onChanged: (text) {
                      setState(() {
                        _filter = text;
                        _highlight = _firstSelectable(_matches);
                      });
                    },
                  ),
                ),
              ),
              Divider(height: 1.0, color: palette.border),
              Flexible(
                child:
                    matches.isEmpty
                        ? Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 14.0),
                          child: Text(
                            widget.emptyLabel,
                            style: palette.smallText.copyWith(color: palette.mutedText),
                          ),
                        )
                        : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.all(4.0),
                          shrinkWrap: true,
                          itemCount: matches.length,
                          itemBuilder: (_, i) {
                            final item = matches[i];
                            if (item.isDivider) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 6.0),
                                child: Container(height: 1.0, color: palette.border),
                              );
                            }
                            final selectable = item.value != null && item.enabled;
                            final highlighted = i == _highlight && selectable;
                            return MouseRegion(
                              cursor:
                                  selectable ? SystemMouseCursors.click : SystemMouseCursors.basic,
                              onEnter: (_) {
                                if (selectable && _highlight != i) {
                                  setState(() => _highlight = i);
                                }
                              },
                              child: Semantics(
                                container: true,
                                button: true,
                                enabled: selectable,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap:
                                      selectable
                                          ? () => Navigator.of(context).pop<T>(item.value)
                                          : null,
                                  child: Container(
                                    constraints: const BoxConstraints(minHeight: 26.0),
                                    decoration: BoxDecoration(
                                      color: highlighted ? highlightBg : null,
                                      borderRadius: BorderRadius.circular(itemRadius),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8.0,
                                      vertical: 4.0,
                                    ),
                                    child: DefaultTextStyle.merge(
                                      style: TextStyle(
                                        color: highlighted ? highlightFg : null,
                                      ),
                                      child: IconTheme.merge(
                                        data: IconThemeData(
                                          color: highlighted ? highlightFg : null,
                                          size: 14.0,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(child: item.child),
                                            if (item.onSecondary != null) ...[
                                              const SizedBox(width: 4.0),
                                              Semantics(
                                                container: true,
                                                button: true,
                                                label: item.secondaryTooltip ?? '',
                                                child: GestureDetector(
                                                  behavior: HitTestBehavior.opaque,
                                                  onTap: () {
                                                    final onSecondary = item.onSecondary!;
                                                    Navigator.of(context).pop();
                                                    onSecondary();
                                                  },
                                                  child: Tooltip(
                                                    message: item.secondaryTooltip ?? '',
                                                    child: Padding(
                                                      padding: const EdgeInsets.all(3.0),
                                                      child: Icon(
                                                        item.secondaryIcon ?? Icons.close,
                                                        size: 13.0,
                                                        color:
                                                            highlighted
                                                                ? highlightFg
                                                                : palette.mutedText,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
              ),
            ],
          ),
        ),
      ),
    );

    final surface =
        palette.isBevel
            ? bevelBox(
              palette: palette,
              sunken: false,
              background: palette.surface,
              padding: const EdgeInsets.all(2.0),
              child: inner,
            )
            : DecoratedBox(
              decoration: BoxDecoration(
                color: palette.surfaceRaised,
                borderRadius: BorderRadius.circular(outerRadius),
                border: Border.all(color: isDark ? palette.borderStrong : palette.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.14),
                    blurRadius: 16.0,
                    offset: const Offset(0.0, 6.0),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(outerRadius),
                child: inner,
              ),
            );

    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => Navigator.of(context).pop(),
            child: const SizedBox.expand(),
          ),
        ),
        Positioned(
          left: widget.anchor.dx,
          top: widget.anchor.dy,
          child: Material(type: MaterialType.transparency, child: surface),
        ),
      ],
    );
  }
}
