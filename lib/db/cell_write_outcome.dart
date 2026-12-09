// How a cell write ended, so each caller shows it its own way: the grid's
// inline edit as a toast, the reference picker inside its popover.

sealed class CellWriteOutcome {
  const CellWriteOutcome();
}

/// The new value is saved.
final class CellWriteSaved extends CellWriteOutcome {
  const CellWriteSaved();
}

/// dbscope didn't send the write: the connection or column is read-only,
/// or the value fails the column's metadata checks.
final class CellWriteNotAllowed extends CellWriteOutcome {
  const CellWriteNotAllowed(this.message);
  final String message;
}

/// The database refused the write (a constraint, a privilege, a type).
final class CellWriteRefused extends CellWriteOutcome {
  const CellWriteRefused(this.message);
  final String message;
}

/// The cell changed since it was loaded, so nothing was written; the
/// table reloads.
final class CellWriteStale extends CellWriteOutcome {
  const CellWriteStale(this.message);
  final String message;
}
