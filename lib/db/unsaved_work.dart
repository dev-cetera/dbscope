// A connection whose edits live only in memory until the person saves them
// (a PGlite dump). Closing it would lose them, so before any close a person
// starts (Disconnect, Cancel, editing or removing the connection, quitting)
// dbscope asks first: `lib/connection/close_prompt.dart`.
//
// An executor opts in by implementing this next to `DbExecutor`.

/// Edits that closing the connection would lose.
abstract interface class HoldsUnsavedWork {
  /// Whether closing now would lose edits. Throws when it can't tell; the
  /// prompt then asks anyway.
  Future<bool> hasUnsavedWork();

  /// Saves the edits, asking the person where when that's needed. False when
  /// they backed out; throws when saving failed.
  Future<bool> saveUnsavedWork();
}
