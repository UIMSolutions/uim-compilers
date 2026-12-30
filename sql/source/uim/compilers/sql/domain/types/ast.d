/// Syntax tree of a script.
module uim.compilers.sql.domain.types.ast;

import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.types.position;
import uim.compilers.sql.domain.types.value;

@safe:

// Expressions

abstract class Expression {
  Position position;
  uint depth = 1; /// Levels of nested expressions, limited by the parser

  /// Direct operands. Subqueries are not included.
  inout(Expression)[] children() inout {
    return null;
  }

  /// Is a query a direct part of this expression?
  bool hasQuery() const {
    return false;
  }
}

final class LiteralExpression : Expression {
  Value value;
}

final class ColumnExpression : Expression {
  string table; /// Empty if not given
  string name;

  // Set by the binder for columns that do not come from the source text
  bool isResolved;
  size_t slot;
  size_t index;
}

/// `*` or `t.*` in a select list
final class StarExpression : Expression {
  string table;
}

/// DEFAULT as a value of INSERT or UPDATE
final class DefaultExpression : Expression {
}

final class UnaryExpression : Expression {
  bool isNot; /// NOT, otherwise the minus sign
  Expression operand;

  override inout(Expression)[] children() inout {
    return [operand];
  }
}

final class BinaryExpression : Expression {
  Operator operator;
  Expression left;
  Expression right;

  override inout(Expression)[] children() inout {
    return [left, right];
  }
}

/// `x IS [NOT] NULL`, `TRUE` or `FALSE`
final class TestExpression : Expression {
  Expression operand;
  Value tested;
  bool isNegated;

  override inout(Expression)[] children() inout {
    return [operand];
  }
}

final class LikeExpression : Expression {
  Expression operand;
  Expression pattern;
  Expression escape; /// null if not given
  bool ignoresCase;
  bool isNegated;

  override inout(Expression)[] children() inout {
    return escape is null ? [operand, pattern] : [operand, pattern, escape];
  }
}

final class BetweenExpression : Expression {
  Expression operand;
  Expression low;
  Expression high;
  bool isNegated;

  override inout(Expression)[] children() inout {
    return [operand, low, high];
  }
}

/// `x IN (1, 2)` or `x IN (SELECT ...)`
final class InExpression : Expression {
  Expression operand;
  Expression[] items;
  Query query; /// null for a list
  bool isNegated;

  override inout(Expression)[] children() inout {
    return [operand] ~ items;
  }

  override bool hasQuery() const {
    return query !is null;
  }
}

/// `(SELECT ...)` or `EXISTS (SELECT ...)`
final class QueryExpression : Expression {
  Query query;
  bool isExists;

  override bool hasQuery() const {
    return true;
  }
}

final class CaseExpression : Expression {
  Expression operand; /// null for CASE WHEN condition
  Expression[] conditions;
  Expression[] results;
  Expression otherwise; /// null if not given

  override inout(Expression)[] children() inout {
    inout(Expression)[] result = conditions ~ results;
    if (operand !is null) {
      result = result ~ operand;
    }
    if (otherwise !is null) {
      result = result ~ otherwise;
    }
    return result;
  }
}

final class CastExpression : Expression {
  Expression operand;
  TypeName type;

  override inout(Expression)[] children() inout {
    return [operand];
  }
}

final class CallExpression : Expression {
  string name; /// Upper case
  Expression[] arguments;
  bool isDistinct;
  bool isStar; /// COUNT(*)

  override inout(Expression)[] children() inout {
    return arguments;
  }
}

/// Written type, such as DECIMAL(10, 2)
struct TypeName {
  string name; /// Upper case
  uint[] arguments;
  Position position;
}

// Queries

struct SelectItem {
  Expression expression;
  string label; /// Empty if not given
}

struct SortItem {
  Expression expression;
  bool isDescending;
  bool nullsFirst;
}

struct CommonTable {
  string name;
  string[] columns;
  Query query;
  Position position;
}

final class Query {
  Position position;
  CommonTable[] commonTables;
  bool isRecursive;
  QueryBody content;
  SortItem[] order;
  Expression limit;  /// null if not given
  Expression offset; /// null if not given
}

abstract class QueryBody {
  Position position;
}

final class SelectBody : QueryBody {
  bool isDistinct;
  SelectItem[] items;
  TableReference from; /// null if not given
  Expression where;
  Expression[] groups;
  Expression having;
}

final class ValuesBody : QueryBody {
  Expression[][] rows;
}

final class SetBody : QueryBody {
  SetOperator operator;
  bool keepsDuplicates; /// ALL
  QueryBody left;
  QueryBody right;
}

/// Query in parentheses as a part of a set operation
final class NestedBody : QueryBody {
  Query query;
}

abstract class TableReference {
  Position position;
}

final class NamedTable : TableReference {
  string name;
  string label; /// Empty if not given
}

final class DerivedTable : TableReference {
  Query query;
  string label;
  string[] columns;
}

final class JoinedTable : TableReference {
  JoinType type;
  TableReference left;
  TableReference right;
  Expression condition; /// null if not given
  string[] shared_;     /// Columns of USING
}

// Statements

abstract class Statement {
  Position position;
}

final class QueryStatement : Statement {
  Query query;
  bool isExplained; /// EXPLAIN
}

final class InsertStatement : Statement {
  string table;
  string[] columns;
  Query source; /// null for DEFAULT VALUES
}

struct Assignment {
  string column;
  Expression value;
  Position position;
}

final class UpdateStatement : Statement {
  string table;
  string label;
  Assignment[] assignments;
  Expression where;
}

final class DeleteStatement : Statement {
  string table;
  string label;
  Expression where;
}

struct ForeignKeyClause {
  string name;
  string[] columns;
  string table;
  string[] targetColumns;
  ReferentialAction onDelete;
  Position position;
}

struct KeyClause {
  string name;
  string[] columns;
  bool isPrimary;
  Position position;
}

struct CheckClause {
  string name;
  Expression condition;
  Position position;
}

struct ColumnClause {
  string name;
  TypeName type;
  bool isRequired;
  bool isIdentity;
  Expression defaultValue; /// null if not given
  Position position;
}

/// Constraints of columns and tables are collected in the same lists.
final class CreateTableStatement : Statement {
  string name;
  bool ignoresExisting;
  ColumnClause[] columns;
  KeyClause[] keys;
  ForeignKeyClause[] foreignKeys;
  CheckClause[] checks;
}

final class CreateIndexStatement : Statement {
  string name;
  string table;
  string[] columns;
  bool isUnique;
  bool ignoresExisting;
}

final class CreateViewStatement : Statement {
  string name;
  string[] columns;
  Query query;
}

enum DropTarget {
  table,
  view,
  index
}

final class DropStatement : Statement {
  DropTarget target;
  string name;
  bool ignoresMissing;
}

enum AlterAction {
  addColumn,
  dropColumn,
  renameColumn,
  renameTable
}

final class AlterTableStatement : Statement {
  AlterAction action;
  string table;
  CreateTableStatement addition; /// The new column with its constraints
  string name;                   /// Existing column
  string newName;
}

enum TransactionAction {
  begin,
  commit,
  rollback
}

final class TransactionStatement : Statement {
  TransactionAction action;
}
