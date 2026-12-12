import 'package:dbscope/connection/profile.dart';
import 'package:flutter/material.dart';
import 'package:widgets/widgets.dart';

import 'plugin.dart' show kPgProxyKind;
import 'sign_in.dart';

Future<ConnectionProfile?> showPgProxyDialog(
  BuildContext context, {
  ConnectionProfile? initial,
}) {
  return showDialog<ConnectionProfile>(
    context: context,
    builder: (_) => _PgProxyDialog(initial: initial),
  );
}

class _PgProxyDialog extends StatefulWidget {
  const _PgProxyDialog({this.initial});
  final ConnectionProfile? initial;

  @override
  State<_PgProxyDialog> createState() => _PgProxyDialogState();
}

class _PgProxyDialogState extends State<_PgProxyDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _proxyUrl;
  late final TextEditingController _sharedSecret;
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _database;
  late final TextEditingController _username;
  late final TextEditingController _password;
  SslMode _ssl = SslMode.require;
  var _readOnly = false;
  PgProxySignIn _signIn = PgProxySignIn.databaseLogin;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _name = TextEditingController(text: i?.name ?? '');
    _proxyUrl = TextEditingController(
      text: (i?.extra[PgProxyExtraKeys.proxyUrl] as String?) ?? 'ws://127.0.0.1:8765',
    );
    _sharedSecret = TextEditingController(
      text: (i?.extra[PgProxyExtraKeys.sharedSecret] as String?) ?? '',
    );
    _signIn = i == null ? PgProxySignIn.databaseLogin : pgProxySignInOf(i);
    _host = TextEditingController(text: i?.host ?? 'localhost');
    _port = TextEditingController(text: '${i?.port ?? 5432}');
    _database = TextEditingController(text: i?.database ?? '');
    _username = TextEditingController(text: i?.username ?? '');
    _password = TextEditingController(text: i?.password ?? '');
    _ssl = i?.sslMode ?? SslMode.require;
    _readOnly = i?.readOnly ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _proxyUrl.dispose();
    _sharedSecret.dispose();
    _host.dispose();
    _port.dispose();
    _database.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final profile = switch (_signIn) {
      PgProxySignIn.databaseLogin => ConnectionProfile(
        id: widget.initial?.id,
        kind: kPgProxyKind,
        name: _name.text.trim(),
        host: _host.text.trim(),
        port: int.tryParse(_port.text.trim()) ?? 5432,
        database: _database.text.trim(),
        username: _username.text.trim(),
        password: _password.text,
        sslMode: _ssl,
        readOnly: _readOnly,
        extra: {
          PgProxyExtraKeys.proxyUrl: _proxyUrl.text.trim(),
          // Kept in `extra`, not the keychain like the password: subwindows
          // have no secure-storage plugin and get the password from the host
          // over RPC, which carries only the password. On web, where this
          // plugin is mostly used, secure storage is browser storage anyway.
          if (_sharedSecret.text.isNotEmpty) PgProxyExtraKeys.sharedSecret: _sharedSecret.text,
        },
      ),
      // The token is the password, so it lives in the keychain; the server
      // behind the URL holds the database login.
      PgProxySignIn.accessToken => ConnectionProfile(
        id: widget.initial?.id,
        kind: kPgProxyKind,
        name: _name.text.trim(),
        password: _password.text,
        readOnly: _readOnly,
        extra: {
          PgProxyExtraKeys.proxyUrl: _proxyUrl.text.trim(),
          PgProxyExtraKeys.signIn: PgProxySignIn.accessToken.name,
        },
      ),
    };
    Navigator.of(context).pop(profile);
  }

  String? _validateRequired(String? value) =>
      (value == null || value.trim().isEmpty) ? 'required' : null;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.initial == null
            ? 'New PostgreSQL connection (via proxy)'
            : 'Edit PostgreSQL connection (via proxy)',
      ),
      content: SizedBox(
        width: 520.0,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: _validateRequired,
                ),
                const SizedBox(height: 16.0),
                const Text(
                  'Proxy',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4.0),
                TextFormField(
                  controller: _proxyUrl,
                  decoration: const InputDecoration(
                    labelText: 'Proxy WebSocket URL',
                    hintText: 'ws://127.0.0.1:8765 or wss://your.host',
                  ),
                  validator: _validateRequired,
                ),
                const SizedBox(height: 8.0),
                InstantDropdown(
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Sign in with'),
                  items: [
                    InstantDropdownItem(
                      label: 'Database user and password',
                      selected: _signIn == PgProxySignIn.databaseLogin,
                      onSelected: () => setState(() => _signIn = PgProxySignIn.databaseLogin),
                    ),
                    InstantDropdownItem(
                      label: 'Access token',
                      selected: _signIn == PgProxySignIn.accessToken,
                      onSelected: () => setState(() => _signIn = PgProxySignIn.accessToken),
                    ),
                  ],
                ),
                ...switch (_signIn) {
                  PgProxySignIn.databaseLogin => _databaseLoginFields(),
                  PgProxySignIn.accessToken => [
                    const SizedBox(height: 8.0),
                    TextFormField(
                      controller: _password,
                      decoration: const InputDecoration(
                        labelText: 'Access token',
                        hintText: 'The server behind the URL holds the database login',
                      ),
                      obscureText: true,
                      // Editing: blank keeps the stored token, as a blank
                      // password does.
                      validator: widget.initial == null ? _validateRequired : null,
                    ),
                  ],
                },
                const SizedBox(height: 8.0),
                SwitchListTile(
                  value: _readOnly,
                  onChanged: (value) => setState(() => _readOnly = value),
                  title: const Text('Read-only'),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Connect')),
      ],
    );
  }

  /// The proxy's shared secret and the Postgres login the proxy binary uses.
  List<Widget> _databaseLoginFields() => [
    const SizedBox(height: 8.0),
    TextFormField(
      controller: _sharedSecret,
      decoration: const InputDecoration(
        labelText: 'Shared secret (optional)',
        hintText: "Matches the proxy's --shared-secret",
      ),
      obscureText: true,
    ),
    const SizedBox(height: 16.0),
    const Text(
      'Postgres',
      style: TextStyle(fontWeight: FontWeight.bold),
    ),
    const SizedBox(height: 4.0),
    Row(
      children: [
        Expanded(
          flex: 3,
          child: TextFormField(
            controller: _host,
            decoration: const InputDecoration(labelText: 'Host'),
            validator: _validateRequired,
          ),
        ),
        const SizedBox(width: 8.0),
        Expanded(
          child: TextFormField(
            controller: _port,
            decoration: const InputDecoration(labelText: 'Port'),
          ),
        ),
      ],
    ),
    const SizedBox(height: 8.0),
    TextFormField(
      controller: _database,
      decoration: const InputDecoration(labelText: 'Database'),
      validator: _validateRequired,
    ),
    const SizedBox(height: 8.0),
    TextFormField(
      controller: _username,
      decoration: const InputDecoration(labelText: 'Username'),
      validator: _validateRequired,
    ),
    const SizedBox(height: 8.0),
    TextFormField(
      controller: _password,
      decoration: const InputDecoration(labelText: 'Password'),
      obscureText: true,
    ),
    const SizedBox(height: 8.0),
    InstantDropdown(
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'SSL mode'),
      items: [
        InstantDropdownItem(
          label: 'disable',
          selected: _ssl == SslMode.disable,
          onSelected: () => setState(() => _ssl = SslMode.disable),
        ),
        InstantDropdownItem(
          label: 'require',
          selected: _ssl == SslMode.require,
          onSelected: () => setState(() => _ssl = SslMode.require),
        ),
        InstantDropdownItem(
          label: 'verify-full',
          selected: _ssl == SslMode.verifyFull,
          onSelected: () => setState(() => _ssl = SslMode.verifyFull),
        ),
      ],
    ),
  ];
}
