import 'package:dbscope/connection/profile.dart';
import 'package:flutter/material.dart';
import 'package:widgets/widgets.dart';

import 'cloudsql_config.dart';

/// New/edit dialog for a Cloud SQL (Postgres via Auth Proxy) connection.
class CloudSqlDialog extends StatefulWidget {
  const CloudSqlDialog({super.key, this.initial});
  final ConnectionProfile? initial;

  @override
  State<CloudSqlDialog> createState() => _CloudSqlDialogState();
}

class _CloudSqlDialogState extends State<CloudSqlDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _instance;
  late final TextEditingController _project;
  late final TextEditingController _database;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _localPort;
  late final TextEditingController _proxyPath;
  late final TextEditingController _gcloudPath;
  var _assignPublicIp = true;
  var _readOnly = true;
  var _passwordVisible = false;
  var _forgetPassword = false;
  var _showAdvanced = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    final config = initial == null ? null : CloudSqlConfig.fromProfile(initial);
    _name = TextEditingController(text: initial?.name ?? 'cloud sql');
    _instance = TextEditingController(
      text: config?.instanceConnectionName ?? '',
    );
    _project = TextEditingController(text: config?.gcpProject ?? '');
    _database = TextEditingController(text: initial?.database ?? 'postgres');
    _username = TextEditingController(text: initial?.username ?? 'postgres');
    _password = TextEditingController(text: initial?.password ?? '');
    _localPort = TextEditingController(
      text: (config?.localPort ?? 9480).toString(),
    );
    _proxyPath = TextEditingController(text: config?.cloudSqlProxyPath ?? '');
    _gcloudPath = TextEditingController(text: config?.gcloudPath ?? '');
    _assignPublicIp = config?.assignPublicIp ?? true;
    _readOnly = initial?.readOnly ?? true;
    // Auto-fill the project from the instance name until the user edits it.
    _instance.addListener(_maybeSyncProject);
  }

  void _maybeSyncProject() {
    final segs = _instance.text.trim().split(':');
    if (segs.isNotEmpty && segs.first.isNotEmpty && _project.text.trim().isEmpty) {
      _project.text = segs.first;
    }
  }

  @override
  void dispose() {
    _instance.removeListener(_maybeSyncProject);
    _name.dispose();
    _instance.dispose();
    _project.dispose();
    _database.dispose();
    _username.dispose();
    _password.dispose();
    _localPort.dispose();
    _proxyPath.dispose();
    _gcloudPath.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final instance = _instance.text.trim();
    final segs = instance.split(':');
    final project = _project.text.trim().isNotEmpty
        ? _project.text.trim()
        : (segs.isNotEmpty ? segs.first : '');
    final instanceName = segs.isNotEmpty ? segs.last : '';
    final port = int.parse(_localPort.text.trim());
    final config = CloudSqlConfig(
      instanceConnectionName: instance,
      gcpProject: project,
      instanceName: instanceName,
      localPort: port,
      assignPublicIp: _assignPublicIp,
      cloudSqlProxyPath: _proxyPath.text.trim(),
      gcloudPath: _gcloudPath.text.trim(),
    );
    final profile = ConnectionProfile(
      id: widget.initial?.id,
      kind: kCloudSqlKind,
      name: _name.text.trim(),
      host: '127.0.0.1',
      port: port,
      database: _database.text.trim(),
      username: _username.text.trim(),
      password: _forgetPassword ? '' : _password.text,
      forgetPassword: _forgetPassword,
      readOnly: _readOnly,
      extra: config.toExtra(),
      tenantFilter: widget.initial?.tenantFilter,
      tableOverrides: widget.initial?.tableOverrides,
    );
    Navigator.of(context).pop(profile);
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: widget.initial == null ? 'New Cloud SQL connection' : 'Edit Cloud SQL connection',
      submitLabel: 'Connect',
      onSubmit: _submit,
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FieldName(
              'Name',
              child: TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: _requiredValidator,
              ),
            ),
            const SizedBox(height: 12.0),
            FieldName(
              'Instance connection name',
              child: TextFormField(
                controller: _instance,
                decoration: const InputDecoration(
                  labelText: 'Instance connection name',
                  hintText: 'project:region:instance',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return 'required';
                  if (value.trim().split(':').length != 3) {
                    return 'expected project:region:instance';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: 12.0),
            FieldName(
              'GCP project (for public-IP toggle)',
              child: TextFormField(
                controller: _project,
                decoration: const InputDecoration(
                  labelText: 'GCP project (for public-IP toggle)',
                ),
              ),
            ),
            const SizedBox(height: 12.0),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: FieldName(
                    'Database',
                    child: TextFormField(
                      controller: _database,
                      decoration: const InputDecoration(labelText: 'Database'),
                      validator: _requiredValidator,
                    ),
                  ),
                ),
                const SizedBox(width: 12.0),
                Expanded(
                  child: FieldName(
                    'Local port',
                    child: TextFormField(
                      controller: _localPort,
                      decoration: const InputDecoration(labelText: 'Local port'),
                      keyboardType: TextInputType.number,
                      validator: (value) {
                        final portNumber = int.tryParse(value?.trim() ?? '');
                        if (portNumber == null || portNumber <= 0 || portNumber > 65535) {
                          return 'invalid';
                        }
                        return null;
                      },
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12.0),
            FieldName(
              'Username',
              child: TextFormField(
                controller: _username,
                decoration: const InputDecoration(labelText: 'Username'),
                validator: _requiredValidator,
              ),
            ),
            const SizedBox(height: 12.0),
            FieldName(
              'Password',
              child: TextFormField(
                controller: _password,
                enabled: !_forgetPassword,
                obscureText: !_passwordVisible,
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: widget.initial == null || _forgetPassword
                      ? null
                      : 'Leave empty to keep the saved password.',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _passwordVisible = !_passwordVisible),
                    icon: Icon(
                      _passwordVisible ? Icons.visibility_off : Icons.visibility,
                      semanticLabel: _passwordVisible ? 'Hide password' : 'Show password',
                    ),
                  ),
                ),
              ),
            ),
            if (widget.initial != null)
              CheckboxListTile(
                value: _forgetPassword,
                onChanged: (value) => setState(() {
                  _forgetPassword = value ?? false;
                  if (_forgetPassword) _password.clear();
                }),
                title: const Text('Forget the saved password'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            const SizedBox(height: 12.0),
            SwitchListTile(
              value: _assignPublicIp,
              onChanged: (value) => setState(() => _assignPublicIp = value),
              title: const Text('Assign public IP on connect'),
              subtitle: const Text(
                'Needed for private-only instances reached from a laptop. '
                'Removed again on disconnect.',
              ),
              contentPadding: EdgeInsets.zero,
            ),
            SwitchListTile(
              value: _readOnly,
              onChanged: (value) => setState(() => _readOnly = value),
              title: const Text('Read-only'),
              subtitle: const Text(
                'Enforced via SET default_transaction_read_only',
              ),
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 4.0),
            Semantics(
              container: true,
              button: true,
              expanded: _showAdvanced,
              child: InkWell(
                onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6.0),
                  child: Row(
                    children: [
                      Icon(
                        _showAdvanced ? Icons.expand_less : Icons.expand_more,
                        size: 18.0,
                      ),
                      const SizedBox(width: 4.0),
                      const Text('Advanced (binary paths)'),
                    ],
                  ),
                ),
              ),
            ),
            if (_showAdvanced) ...[
              FieldName(
                'cloud-sql-proxy path (optional)',
                child: TextFormField(
                  controller: _proxyPath,
                  decoration: const InputDecoration(
                    labelText: 'cloud-sql-proxy path (optional)',
                    hintText: 'auto-detected from PATH if blank',
                  ),
                ),
              ),
              const SizedBox(height: 12.0),
              FieldName(
                'gcloud path (optional)',
                child: TextFormField(
                  controller: _gcloudPath,
                  decoration: const InputDecoration(
                    labelText: 'gcloud path (optional)',
                    hintText: 'auto-detected from PATH if blank',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String? _requiredValidator(String? value) =>
      (value == null || value.trim().isEmpty) ? 'required' : null;
}
