import 'package:flutter/material.dart';

import 'form_dialog.dart';

/// How long a toast message stays on screen before it disappears.
const _kToastDuration = Duration(seconds: 3);

/// Show a transient message in the bottom snack bar.
void showToast(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), duration: _kToastDuration),
  );
}

/// Two-button confirmation dialog. Returns `true` if the user confirms.
///
/// Uses [AppFormDialog] for consistent desktop dialog chrome across all
/// themes. When [destructive] is true the primary action uses the error
/// palette so deletes stand out.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder:
        (dialogContext) => AppFormDialog(
          title: title,
          width: 380.0,
          cancelLabel: cancelLabel,
          submitLabel: confirmLabel,
          destructive: destructive,
          onSubmit: () => Navigator.of(dialogContext).pop(true),
          content: Text(message),
        ),
  );
  return ok ?? false;
}
