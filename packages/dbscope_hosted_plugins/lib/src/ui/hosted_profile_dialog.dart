import 'package:dbscope/connection/profile.dart';
import 'package:flutter/material.dart';

import '../hosted_connection_kind.dart';
import '../hosted_session.dart';
import '../hosted_sign_in.dart';
import 'plugin_icon.dart';
import 'sign_in_panel.dart';

/// New / edit connection for a hosted connection kind: a name, and a
/// browser sign-in in place of host, user and password.
Future<ConnectionProfile?> showHostedProfileDialog(
  BuildContext context, {
  required HostedConnectionKind kind,
  ConnectionProfile? initial,
}) => showDialog<ConnectionProfile>(
  context: context,
  builder: (_) => _HostedProfileDialog(kind: kind, initial: initial),
);

class _HostedProfileDialog extends StatefulWidget {
  const _HostedProfileDialog({required this.kind, required this.initial});
  final HostedConnectionKind kind;
  final ConnectionProfile? initial;

  @override
  State<_HostedProfileDialog> createState() => _HostedProfileDialogState();
}

class _HostedProfileDialogState extends State<_HostedProfileDialog> {
  final _name = TextEditingController();
  HostedSession? _session;
  HostedAccount? _account;
  var _readOnly = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _name.text = initial?.name ?? widget.kind.spec.label;
    _readOnly = initial?.readOnly ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// An edit may keep the saved session; a new connection must sign in.
  bool get _canSave => _name.text.trim().isNotEmpty && (_session != null || widget.initial != null);

  bool get _forcedReadOnly => _account?.readOnly ?? false;

  void _save() {
    final initial = widget.initial;
    final kind = widget.kind;
    final account = _account;
    final name = _name.text.trim();
    final readOnly = _readOnly || _forcedReadOnly;
    // Empty keeps the session already saved for this connection.
    final password = _session?.encode() ?? '';
    final profile = initial == null
        ? ConnectionProfile(
            kind: kind.id,
            name: name,
            host: kind.manifest.publisher,
            database: kind.spec.label,
            username: account?.displayName ?? '',
            password: password,
            readOnly: readOnly,
          )
        : initial.copyWith(
            name: name,
            username: account == null ? initial.username : (account.displayName ?? ''),
            password: password,
            readOnly: readOnly,
          );
    Navigator.of(context).pop(profile);
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final initial = widget.initial;
    final signedInAs = initial == null || initial.username.isEmpty ? null : initial.username;
    return AlertDialog(
      title: Row(
        children: [
          PluginIcon(url: kind.manifest.iconUrl),
          const SizedBox(width: 12.0),
          Expanded(
            child: Text(
              initial == null ? 'New ${kind.spec.label} connection' : 'Edit ${initial.name}',
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480.0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('From ${kind.manifest.name}, published by ${kind.manifest.publisher}.'),
            const SizedBox(height: 12.0),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16.0),
            SignInPanel(
              kind: kind,
              status: switch ((initial, signedInAs)) {
                (null, _) => 'Sign in to ${kind.manifest.publisher} in your browser.',
                (_, null) => 'Signed in.',
                (_, final String name) => 'Signed in as $name.',
              },
              onSignedIn: (session, account) => setState(() {
                _session = session;
                _account = account;
              }),
            ),
            const SizedBox(height: 8.0),
            SwitchListTile(
              value: _readOnly || _forcedReadOnly,
              onChanged: _forcedReadOnly ? null : (value) => setState(() => _readOnly = value),
              title: const Text('Read-only'),
              subtitle: _forcedReadOnly ? const Text('This login is read-only.') : null,
              contentPadding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _canSave ? _save : null, child: const Text('Save')),
      ],
    );
  }
}
