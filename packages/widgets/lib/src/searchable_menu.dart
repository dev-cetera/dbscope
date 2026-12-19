import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  });
  final T? value;
  final String searchKey;
  final Widget child;
  final bool enabled;

  /// Optional inline secondary action. When non-null, a trailing
  /// [secondaryIcon] is rendered to the right of [child]; clicking it
  /// runs [onSecondary] and closes the popup without selecting the
  /// row. Use for per-row destructive affordances (delete, etc.) that
  /// don't need their own row.
  final VoidCallback? onSecondary;
  final IconData? secondaryIcon;
  final String? secondaryTooltip;
}

/// Opens a popup anchored at [position] (in global coordinates) with a
/// text filter at the top and the matching subset of [items] below.
/// Type-to-narrow; Up/Down moves the highlight; Enter selects; Escape
/// cancels. Returns the [SearchableMenuItem.value] of the chosen row,
/// or null when dismissed.
///
/// [hint] is the placeholder text in the filter box; [emptyLabel] is
/// shown when no items match. Width is fixed to [width]; height adapts
/// to contents up to [maxHeight].
Future<T?> showSearchableMenu<T>({
  required BuildContext context,
  required Offset position,
  required List<SearchableMenuItem<T>> items,
  String hint = 'Filter...',
  String emptyLabel = 'No matches',
  double width = 320,
  double maxHeight = 360,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (overlay == null) return null;
  final screen = overlay.size;
  // Clamp position so the popup never paints off-screen.
  final x = position.dx.clamp(
    0.0,
    (screen.width - width).clamp(0.0, screen.width),
  );
  final y = position.dy.clamp(
    0.0,
    (screen.height - maxHeight).clamp(0.0, screen.height),
  );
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

  static const _kEstimatedRowHeight = 32.0;

  @override
  void initState() {
    super.initState();
    _highlight = _firstSelectable(_matches);
    // Autofocus after the route's enter transition so the keystrokes
    // that opened the menu don't get captured by the field.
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
      if (items[i].value != null && items[i].enabled) return i;
    }
    return -1;
  }

  List<SearchableMenuItem<T>> get _matches {
    if (_filter.isEmpty) return widget.items;
    final filterText = _filter.toLowerCase();
    return widget.items.where((e) => e.searchKey.toLowerCase().contains(filterText)).toList();
  }

  void _moveHighlight(int delta) {
    final matches = _matches;
    final selectable = <int>[
      for (var i = 0; i < matches.length; i++)
        if (matches[i].value != null && matches[i].enabled) i,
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
    if (picked.value == null || !picked.enabled) return;
    Navigator.of(context).pop<T>(picked.value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final matches = _matches;
    return Stack(
      children: [
        // Tap-outside-to-dismiss layer.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
        Positioned(
          left: widget.anchor.dx,
          top: widget.anchor.dy,
          child: Material(
            elevation: palette.isBevel ? 2.0 : 8.0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(palette.cornerRadius),
              side: BorderSide(color: palette.border),
            ),
            clipBehavior: Clip.antiAlias,
            color: palette.surfaceRaised,
            child: SizedBox(
              width: widget.width,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: widget.maxHeight),
                child: CallbackShortcuts(
                  bindings: <ShortcutActivator, VoidCallback>{
                    const SingleActivator(LogicalKeyboardKey.escape):
                        () => Navigator.of(context).pop(),
                    const SingleActivator(LogicalKeyboardKey.arrowDown): () => _moveHighlight(1),
                    const SingleActivator(LogicalKeyboardKey.arrowUp): () => _moveHighlight(-1),
                    const SingleActivator(LogicalKeyboardKey.enter): _selectHighlight,
                    const SingleActivator(LogicalKeyboardKey.numpadEnter): _selectHighlight,
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6.0, 6.0, 6.0, 4.0),
                        child: FieldName(
                          widget.hint,
                          child: TextField(
                            controller: _filterController,
                            focusNode: _filterFocus,
                            decoration: InputDecoration(
                              hintText: widget.hint,
                              isDense: true,
                              prefixIcon: const Icon(Icons.search, size: 16.0),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8.0,
                                vertical: 8.0,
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
                      const Divider(height: 1.0),
                      Flexible(
                        child:
                            matches.isEmpty
                                ? Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Text(
                                    widget.emptyLabel,
                                    style: TextStyle(color: theme.hintColor),
                                  ),
                                )
                                : ListView.builder(
                                  controller: _scrollController,
                                  shrinkWrap: true,
                                  itemCount: matches.length,
                                  itemBuilder: (_, i) {
                                    final item = matches[i];
                                    final selectable = item.value != null && item.enabled;
                                    final highlighted = i == _highlight;
                                    return Semantics(
                                      container: true,
                                      button: true,
                                      enabled: selectable,
                                      child: InkWell(
                                        onTap:
                                            selectable
                                                ? () => Navigator.of(
                                                  context,
                                                ).pop<T>(item.value)
                                                : null,
                                        child: Container(
                                          color:
                                              highlighted && selectable
                                                  ? palette.rowSelected
                                                  : null,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8.0,
                                            vertical: 6.0,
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
                                                        padding: const EdgeInsets.all(
                                                          4.0,
                                                        ),
                                                        child: Icon(
                                                          item.secondaryIcon ?? Icons.close,
                                                          size: 14.0,
                                                          color: theme.hintColor,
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
                                    );
                                  },
                                ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
