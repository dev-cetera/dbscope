part of '../sidebar.dart';

class _ConnectionPicker extends StatelessWidget {
  const _ConnectionPicker({required this.registry, required this.onReload});
  final ConnectionRegistry registry;
  final Future<void> Function() onReload;

  Future<void> _openMenu(BuildContext context, Offset globalPosition) async {
    // Pull a fresh list every time so a saved-from-another-window
    // connection shows up.
    await registry.reloadProfiles();
    if (!context.mounted) return;
    final profile = registry.profile;
    final profiles = registry.profiles;
    final items = <SearchableMenuItem<_PickerAction>>[
      for (final savedProfile in profiles)
        SearchableMenuItem<_PickerAction>(
          value: _PickerAction(_ActionKind.switchTo, id: savedProfile.id),
          searchKey: savedProfile.name,
          child: Row(
            children: [
              Icon(
                savedProfile.id == registry.activeId
                    ? Icons.radio_button_on
                    : Icons.radio_button_off,
                size: 14.0,
              ),
              const SizedBox(width: 8.0),
              Expanded(
                child: Text(
                  savedProfile.name,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (savedProfile.readOnly)
                Builder(
                  builder: (badgeContext) {
                    final badgeTheme = Theme.of(badgeContext);
                    final badgePalette = AppPalette.of(badgeContext);
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4.0,
                        vertical: 1.0,
                      ),
                      decoration: BoxDecoration(
                        color: badgeTheme.colorScheme.tertiaryContainer,
                        borderRadius: BorderRadius.circular(badgePalette.cornerRadius),
                      ),
                      child: Text(
                        'RO',
                        style: TextStyle(
                          fontSize: 9.0,
                          color: badgeTheme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      if (profiles.isNotEmpty) const SearchableMenuItem<_PickerAction>.divider(),
      const SearchableMenuItem<_PickerAction>(
        value: _PickerAction(_ActionKind.add),
        searchKey: 'add connection new',
        child: Row(
          children: [
            Icon(Icons.add, size: 14.0),
            SizedBox(width: 8.0),
            Text('Add connection…'),
          ],
        ),
      ),
      const SearchableMenuItem<_PickerAction>(
        value: _PickerAction(_ActionKind.refresh),
        searchKey: 'refresh list reload',
        child: Row(
          children: [
            Icon(Icons.refresh, size: 14.0),
            SizedBox(width: 8.0),
            Text('Refresh list'),
          ],
        ),
      ),
      if (profile != null) ...[
        const SearchableMenuItem<_PickerAction>.divider(),
        SearchableMenuItem<_PickerAction>(
          value: _PickerAction(_ActionKind.edit, id: profile.id),
          searchKey: 'edit current settings',
          child: const Row(
            children: [
              Icon(Icons.edit_outlined, size: 14.0),
              SizedBox(width: 8.0),
              Text('Edit current…'),
            ],
          ),
        ),
        SearchableMenuItem<_PickerAction>(
          value: _PickerAction(_ActionKind.toggleRo, id: profile.id),
          searchKey: 'read-only readonly toggle',
          child: Row(
            children: [
              Icon(
                registry.isReadOnly ? Icons.lock_open : Icons.lock_outline,
                size: 14.0,
              ),
              const SizedBox(width: 8.0),
              Text(registry.isReadOnly ? 'Make read-write' : 'Make read-only'),
            ],
          ),
        ),
        SearchableMenuItem<_PickerAction>(
          value: _PickerAction(_ActionKind.remove, id: profile.id),
          searchKey: 'remove delete current',
          child: const Row(
            children: [
              Icon(Icons.delete_outline, size: 14.0),
              SizedBox(width: 8.0),
              Text('Remove current'),
            ],
          ),
        ),
        const SearchableMenuItem<_PickerAction>(
          value: _PickerAction(_ActionKind.disconnect),
          searchKey: 'disconnect',
          child: Row(
            children: [
              Icon(Icons.power_settings_new, size: 14.0),
              SizedBox(width: 8.0),
              Text('Disconnect'),
            ],
          ),
        ),
      ],
    ];
    final action = await showSearchableMenu<_PickerAction>(
      context: context,
      position: globalPosition,
      items: items,
      hint: 'Find connection or action…',
    );
    if (action == null || !context.mounted) return;
    switch (action.kind) {
      case _ActionKind.switchTo:
        await registry.setActive(action.id, context: context);
      case _ActionKind.add:
        final created = await showAddConnectionDialog(context);
        if (created == null || !context.mounted) return;
        await registry.connectProfile(created, context: context);
        AppState.instance.notifyChange();
      case _ActionKind.edit:
        final target = registry.profileById(action.id!);
        if (target == null) return;
        final edited = await showAddConnectionDialog(context, initial: target);
        if (edited != null) {
          await registry.updateProfile(edited);
          if (!context.mounted) return;
          if (registry.activeId == edited.id) {
            if (!await mayCloseConnections(context, [edited.id])) return;
            await registry.killConnection(edited.id);
            if (!context.mounted) return;
            await registry.connectActive(context: context);
          }
        }
      case _ActionKind.remove:
        final target = registry.profileById(action.id!);
        if (target == null) return;
        final ok = await confirmDialog(
          context,
          title: 'Remove "${target.name}"?',
          message: 'Saved credentials will be deleted.',
          confirmLabel: 'Remove',
          destructive: true,
        );
        if (ok && context.mounted && await mayCloseConnections(context, [target.id])) {
          await registry.removeProfile(target.id);
          AppState.instance.closeTabsForConnection(target.id);
        }
      case _ActionKind.disconnect:
        if (await mayCloseConnections(context, [registry.activeId])) {
          await registry.disconnect();
        }
      case _ActionKind.toggleRo:
        final target = registry.profileById(action.id!);
        if (target == null) return;
        await registry.setReadOnly(target.id, readOnly: !registry.isReadOnly);
      case _ActionKind.refresh:
        await registry.reloadProfiles();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final profile = registry.profile;
    final statusColor = profile == null
        ? palette.mutedText
        : (registry.isConnected ? palette.typeBool : theme.colorScheme.error);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8.0, 6.0, 6.0, 6.0),
      child: Row(
        children: [
          Expanded(
            child: Builder(
              builder: (buttonContext) => Semantics(
                container: true,
                button: true,
                label: 'Connections',
                child: InkWell(
                  borderRadius: BorderRadius.circular(palette.cornerRadius),
                  onTap: () {
                    final box = buttonContext.findRenderObject() as RenderBox?;
                    if (box == null) return;
                    final origin = box.localToGlobal(
                      Offset(0.0, box.size.height + 2.0),
                    );
                    unawaited(_openMenu(buttonContext, origin));
                  },
                  child: Tooltip(
                    message: 'Switch or manage connections',
                    child: Container(
                      height: 26.0,
                      padding: const EdgeInsets.symmetric(horizontal: 6.0),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(palette.cornerRadius),
                        border: Border.all(
                          color: palette.isBevel
                              ? palette.border
                              : palette.border.withValues(alpha: 0.8),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 7.0,
                            height: 7.0,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7.0),
                          Expanded(
                            child: Text(
                              profile == null ? 'No connection' : profile.name,
                              style: palette.boldText,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                          Icon(Icons.unfold_more, size: 14.0, color: palette.mutedText),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4.0),
          if (registry.isConnecting)
            const Padding(
              padding: EdgeInsets.all(5.0),
              child: SizedBox(
                width: 14.0,
                height: 14.0,
                child: CircularProgressIndicator(strokeWidth: 2.0),
              ),
            )
          else if (profile != null)
            IconButton(
              tooltip: 'Refresh schema',
              icon: const Icon(Icons.refresh, size: 15.0, semanticLabel: 'Refresh'),
              onPressed: () async => onReload(),
            ),
        ],
      ),
    );
  }
}

enum _ActionKind { switchTo, add, edit, remove, disconnect, toggleRo, refresh }

class _PickerAction {
  const _PickerAction(this.kind, {this.id});
  final _ActionKind kind;
  final String? id;
}
