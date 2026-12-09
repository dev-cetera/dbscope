// What the database login itself may do with one table, read from Postgres
// (`has_table_privilege`). This is the database's own answer, separate from
// schema-metadata access control (`lib/meta/access_policy.dart`): a login
// granted only SELECT gets a read-only grid with a plain reason, whatever the
// metadata says, instead of an edit that fails with "permission denied".
//
// SQLite has no privileges, so every SQLite table reports [TablePrivileges.all].

class TablePrivileges {
  const TablePrivileges({
    required this.select,
    required this.insert,
    required this.update,
    required this.delete,
  });

  /// Every privilege: SQLite tables, and a table before its privileges load.
  static const all = TablePrivileges(
    select: true,
    insert: true,
    update: true,
    delete: true,
  );

  final bool select;
  final bool insert;
  final bool update;
  final bool delete;

  /// Null when the login may edit cells here; else why not.
  String? get whyNoUpdate => update
      ? null
      : 'Your database login has no UPDATE privilege on this table, so cells cannot be edited.';

  /// Null when the login may insert rows here; else why not.
  String? get whyNoInsert => insert
      ? null
      : 'Your database login has no INSERT privilege on this table, so rows cannot be added.';

  /// Null when the login may delete rows here; else why not.
  String? get whyNoDelete => delete
      ? null
      : 'Your database login has no DELETE privilege on this table, so rows cannot be deleted.';

  /// One line for the grid's banner when the login lacks any write
  /// privilege; null when it has them all.
  String? get notice {
    final missing = [
      if (!update) 'UPDATE',
      if (!insert) 'INSERT',
      if (!delete) 'DELETE',
    ];
    if (missing.isEmpty) return null;
    if (missing.length == 3) {
      return 'Read-only: your database login can only read this table '
          '(no UPDATE, INSERT or DELETE privilege).';
    }
    return 'Your database login has no ${_joinAnd(missing)} privilege on '
        'this table.';
  }

  @override
  String toString() =>
      'TablePrivileges(select: $select, insert: $insert, update: $update, delete: $delete)';
}

String _joinAnd(List<String> words) {
  if (words.length == 1) return words.single;
  return '${words.sublist(0, words.length - 1).join(', ')} or ${words.last}';
}
