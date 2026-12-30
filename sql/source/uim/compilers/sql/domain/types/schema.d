module uim.compilers.sql.domain.types.schema;

import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.types.datatype;

@safe:

struct ColumnSchema {
  string name;
  DataType type;
  bool isRequired;  /// NOT NULL
  bool isIdentity;  /// Numbered automatically if no value is given
  bool isDropped;   /// Keeps its place, so that the numbers of other columns stay valid
}

struct IndexSchema {
  uint id;
  string name;
  size_t[] columns;
  bool isUnique;
  bool isConstraint; /// Belongs to PRIMARY KEY, UNIQUE or FOREIGN KEY and cannot be dropped alone
}

struct ForeignKeySchema {
  string name;
  size_t[] columns;
  uint target;            /// Id of the referenced table
  size_t[] targetColumns; /// In the order of a unique index
  ReferentialAction onDelete;
}

/// Definition of a table. Changes create a new version, because compiled statements refer to it.
final class TableSchema {
  uint id;
  string name;
  ColumnSchema[] columns;
  IndexSchema[] indexes;
  ForeignKeySchema[] foreignKeys;

  this(uint id, string name) {
    this.id = id;
    this.name = name;
  }

  TableSchema copy() const {
    auto result = new TableSchema(id, name);
    result.columns = columns.dup;
    foreach (index; indexes) {
      result.indexes ~= IndexSchema(index.id, index.name, index.columns.dup, index.isUnique, index.isConstraint);
    }
    foreach (key; foreignKeys) {
      result.foreignKeys ~= ForeignKeySchema(key.name, key.columns.dup, key.target, key.targetColumns.dup, key.onDelete);
    }
    return result;
  }
}
