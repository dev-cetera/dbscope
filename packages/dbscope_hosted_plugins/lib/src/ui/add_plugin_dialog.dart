import 'package:flutter/material.dart';

import '../hosted_http.dart';
import '../hosted_plugin_loader.dart';
import '../manifest.dart';
import 'plugin_icon.dart';

/// File ▸ Add plugin from URL…: fetch a manifest, show who publishes it and
/// what it adds, and install it only after the user says yes.
Future<void> showAddPluginDialog(BuildContext context, {required HostedPluginLoader loader}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _AddPluginDialog(loader: loader),
    );

class _AddPluginDialog extends StatefulWidget {
  const _AddPluginDialog({required this.loader});
  final HostedPluginLoader loader;

  @override
  State<_AddPluginDialog> createState() => _AddPluginDialogState();
}

class _AddPluginDialogState extends State<_AddPluginDialog> {
  final _url = TextEditingController();
  var _busy = false;
  String? _error;
  HostedPluginManifest? _manifest;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    setState(() {
      _busy = true;
      _error = null;
      _manifest = null;
    });
    try {
      final manifest = await widget.loader.preview(parsePluginUrl(_url.text));
      if (!mounted) return;
      setState(() => _manifest = manifest);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add(HostedPluginManifest manifest) async {
    setState(() => _busy = true);
    try {
      await widget.loader.add(manifest);
      if (!mounted) return;
      Navigator.of(context).pop();
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final manifest = _manifest;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Add plugin from URL'),
      content: SizedBox(
        width: 520.0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _url,
              autofocus: true,
              enabled: !_busy && manifest == null,
              decoration: const InputDecoration(
                labelText: 'Plugin URL',
                hintText: 'https://api.example.com/v1/dbscope-plugin',
              ),
              onSubmitted: (_) => _fetch(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12.0),
                child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (manifest != null) ...[
              const SizedBox(height: 16.0),
              _ManifestSummary(manifest: manifest),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (manifest == null)
          FilledButton(onPressed: _busy ? null : _fetch, child: const Text('Fetch'))
        else
          FilledButton(
            onPressed: _busy ? null : () => _add(manifest),
            child: const Text('Add plugin'),
          ),
      ],
    );
  }
}

/// Who publishes the plugin and what it adds, for the user to judge before
/// adding it.
class _ManifestSummary extends StatelessWidget {
  const _ManifestSummary({required this.manifest});
  final HostedPluginManifest manifest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final otherHosts = manifest.otherHosts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            PluginIcon(url: manifest.iconUrl, size: 40.0),
            const SizedBox(width: 12.0),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(manifest.name, style: theme.textTheme.titleMedium),
                  Text('Published by ${manifest.publisher}', style: theme.textTheme.bodyLarge),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12.0),
        const Text('It adds these connection kinds to New connection:'),
        for (final kind in manifest.kinds) Text('  •  ${kind.label}'),
        if (otherHosts.isNotEmpty) ...[
          const SizedBox(height: 8.0),
          Text('Besides ${manifest.publisher}, it talks to: ${otherHosts.join(', ')}.'),
        ],
        const SizedBox(height: 8.0),
        Text(
          'A plugin runs no code on this machine. It says where to sign in and where to send SQL; '
          'you sign in in your browser, and the database it reaches belongs to ${manifest.publisher}. '
          'Only add plugins from publishers you trust.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
