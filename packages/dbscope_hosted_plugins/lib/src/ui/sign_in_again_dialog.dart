import 'package:flutter/material.dart';

import '../hosted_connection_kind.dart';
import '../hosted_session.dart';
import 'sign_in_panel.dart';

/// Asks the user to sign in again when a connection's session has expired
/// (or was never made). Returns the new session, or null if they cancel.
Future<HostedSession?> showSignInAgainDialog(
  BuildContext context, {
  required HostedConnectionKind kind,
  required bool expired,
}) => showDialog<HostedSession>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    title: Text('Sign in to ${kind.spec.label}'),
    content: SizedBox(
      width: 440.0,
      child: SignInPanel(
        kind: kind,
        status: expired ? 'Your sign-in has expired.' : 'You are not signed in.',
        onSignedIn: (session, _) => Navigator.of(dialogContext).pop(session),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
    ],
  ),
);
