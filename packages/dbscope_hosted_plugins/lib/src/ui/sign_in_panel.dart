import 'dart:async';

import 'package:flutter/material.dart';

import '../hosted_connection_kind.dart';
import '../hosted_session.dart';
import '../hosted_sign_in.dart';

/// A sign-in button with its status line ("Signed in as …", or what went
/// wrong). Used by the connection dialog and the sign-in-again dialog.
class SignInPanel extends StatefulWidget {
  const SignInPanel({
    super.key,
    required this.kind,
    required this.onSignedIn,
    required this.status,
  });

  final HostedConnectionKind kind;
  final void Function(HostedSession session, HostedAccount account) onSignedIn;

  /// The line shown before this panel signs in.
  final String status;

  @override
  State<SignInPanel> createState() => _SignInPanelState();
}

class _SignInPanelState extends State<SignInPanel> {
  var _busy = false;
  String? _status;
  String? _error;

  void _signIn() {
    // Started without an `await` first, so a web popup opens inside this
    // click (browsers block popups opened later).
    final session = widget.kind.signIn.signIn(widget.kind.spec.signIn);
    setState(() {
      _busy = true;
      _error = null;
    });
    unawaited(_finish(session));
  }

  Future<void> _finish(Future<HostedSession> pending) async {
    try {
      final session = await pending;
      final account = await widget.kind.signIn.account(widget.kind.spec, session);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = signedInLine(account);
      });
      widget.onSignedIn(session, account);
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
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_status ?? widget.status),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12.0),
        if (_busy)
          const SizedBox.square(dimension: 20.0, child: CircularProgressIndicator(strokeWidth: 2.0))
        else
          FilledButton(
            onPressed: _signIn,
            child: Text(_status == null ? 'Sign in' : 'Sign in again'),
          ),
      ],
    );
  }
}

/// "Signed in as …" for [account], or a plain "Signed in." when the plugin
/// has no "who am I" endpoint.
String signedInLine(HostedAccount account) {
  final name = account.displayName;
  final readOnly = account.readOnly ?? false;
  final who = name == null ? 'Signed in' : 'Signed in as $name';
  return readOnly ? '$who (read-only).' : '$who.';
}
