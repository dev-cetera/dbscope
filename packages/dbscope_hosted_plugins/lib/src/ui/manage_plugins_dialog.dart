import 'package:flutter/material.dart';

import '../hosted_plugin_loader.dart';
import '../manifest.dart';
import 'plugin_icon.dart';

/// File ▸ Hosted plugins…: the installed plugins, any problem with each,
/// and a Remove button.
Future<void> showManagePluginsDialog(BuildContext context, {required HostedPluginLoader loader}) =>
    showDialog<void>(
      context: context,
      builder: (dialogContext) => ListenableBuilder(
        listenable: loader,
        builder: (_, _) => AlertDialog(
          title: const Text('Hosted plugins'),
          content: SizedBox(
            width: 560.0,
            child: loader.installed.isEmpty && loader.problems.isEmpty
                ? const Text('No hosted plugins. Add one with File ▸ Add plugin from URL…')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final manifest in loader.installed)
                        _InstalledPluginTile(
                          manifest: manifest,
                          problems: [
                            for (final problem in loader.problems)
                              if (problem.url == manifest.sourceUrl) problem.message,
                          ],
                          onRemove: () => _confirmRemove(dialogContext, loader, manifest),
                        ),
                      for (final problem in loader.problems)
                        if (!loader.installed.any((manifest) => manifest.sourceUrl == problem.url))
                          ListTile(
                            leading: const Icon(Icons.error_outline),
                            title: Text(problem.pluginName),
                            subtitle: Text(problem.message),
                          ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );

Future<void> _confirmRemove(
  BuildContext context,
  HostedPluginLoader loader,
  HostedPluginManifest manifest,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (confirmContext) => AlertDialog(
      title: Text('Remove ${manifest.name}?'),
      content: const Text(
        'Its connection kinds leave New connection. Saved connections that use them stay, '
        "but can't connect until you add the plugin again.",
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(confirmContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(confirmContext).pop(true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  await loader.remove(manifest.sourceUrl);
}

class _InstalledPluginTile extends StatelessWidget {
  const _InstalledPluginTile({
    required this.manifest,
    required this.problems,
    required this.onRemove,
  });
  final HostedPluginManifest manifest;
  final List<String> problems;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    return ListTile(
      leading: PluginIcon(url: manifest.iconUrl),
      title: Text('${manifest.name} — ${manifest.publisher}'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(manifest.kinds.map((kind) => kind.label).join(', ')),
          Text(manifest.sourceUrl.toString()),
          for (final problem in problems) Text(problem, style: TextStyle(color: errorColor)),
        ],
      ),
      trailing: TextButton(onPressed: onRemove, child: const Text('Remove')),
    );
  }
}
