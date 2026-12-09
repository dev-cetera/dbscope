import 'package:flutter/material.dart';

import '../offer.dart';
import '../offer_fetcher.dart';
import '../quick_connect.dart';

/// File ▸ Quick connect…: paste the address a tool printed, and dbscope
/// fetches the connection it offers and opens it.
Future<void> showQuickConnectDialog(BuildContext context, {required QuickConnect quickConnect}) =>
    showDialog<void>(
      context: context,
      builder: (_) => QuickConnectDialog(quickConnect: quickConnect),
    );

class QuickConnectDialog extends StatefulWidget {
  const QuickConnectDialog({super.key, required this.quickConnect});
  final QuickConnect quickConnect;

  @override
  State<QuickConnectDialog> createState() => _QuickConnectDialogState();
}

class _QuickConnectDialogState extends State<QuickConnectDialog> {
  final _address = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.quickConnect.connect(parseOfferAddress(_address.text));
      if (!mounted) return;
      Navigator.of(context).pop();
    } on QuickConnectException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Quick connect'),
      content: SizedBox(
        width: 520.0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Paste the address a tool gave you. dbscope fetches its connection and opens it.',
            ),
            const SizedBox(height: 12.0),
            TextField(
              controller: _address,
              autofocus: true,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Address',
                hintText: 'http://127.0.0.1:…',
              ),
              onSubmitted: (_) => _connect(),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 12.0),
                child: LinearProgressIndicator(),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12.0),
                child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _busy ? null : _connect, child: const Text('Connect')),
      ],
    );
  }
}
