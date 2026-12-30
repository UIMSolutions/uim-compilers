module uim.compilers.python.domain.types.ast;

import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.types.position;
import uim.compilers.python.domain.types.scopes;
import uim.compilers.python.domain.types.value;

@safe:

// Expressions

abstract class Expression {
  Position position;
}

final class ConstantExpression : Expression {
  Value value;
}

final class NameExpression : Expression {
  string name;
}

/// f-string
final class JoinedTextExpression : Expression {
  Expression[] parts;
}

final class FormattedExpression : Expression {
  Expression value;
  char conversion = 0;         /// 'r', 's', 'a' or 0
  JoinedTextExpression format; /// May be null
}

final class BinaryExpression : Expression {
  BinaryOperator operator;
  Expression left;
  Expression right;
}

final class UnaryExpression : Expression {
  UnaryOperator operator;
  Expression operand;
}

/// `and` or `or`
final class LogicalExpression : Expression {
  bool isAnd;
  Expression[] operands;
}

/// Chain such as `a < b < c`
final class CompareExpression : Expression {
  Expression first;
  Comparison[] operators;
  Expression[] operands;
}

final class ConditionalExpression : Expression {
  Expression condition;
  Expression whenTrue;
  Expression whenFalse;
}

struct Argument {
  string name;      /// Null for positional arguments
  Expression value;
  ubyte stars;      /// 1 for `*value`, 2 for `**value`
}

final class CallExpression : Expression {
  Expression callee;
  Argument[] arguments;
}

final class AttributeExpression : Expression {
  Expression object;
  string name;
}

final class IndexExpression : Expression {
  Expression object;
  Expression index;
}

/// Bounds of an index such as `a[1:2]`, null if they are omitted
final class SliceExpression : Expression {
  Expression start;
  Expression stop;
  Expression step;
}

final class StarredExpression : Expression {
  Expression value;
}

/// List, tuple or set display
final class SequenceExpression : Expression {
  ValueKind kind;
  Expression[] items;
}

final class DictionaryExpression : Expression {
  Expression[] keys; /// Null for `**value`
  Expression[] values;
}

final class LambdaExpression : Expression {
  FunctionNode function_;
}

struct ComprehensionClause {
  Expression target;
  Expression iterable;
  Expression[] conditions;
}

/// List, set, dictionary (with a key) or generator expression
final class ComprehensionExpression : Expression {
  ValueKind kind; /// `iterator` for a generator expression
  Expression key;
  Expression value;
  ComprehensionClause[] clauses;
  Scope scope_;
}

final class YieldExpression : Expression {
  Expression value; /// May be null
  bool isFrom;
}

/// `name := value`
final class NamedExpression : Expression {
  NameExpression target;
  Expression value;
}

// Functions

enum ParameterKind {
  positionalOnly,
  regular,
  keywordOnly,
  rest,       /// `*args`
  keywords    /// `**kwargs`
}

struct Parameter {
  string name;
  ParameterKind kind;
  Expression defaultValue; /// May be null
  Position position;
}

/// Function or lambda expression
final class FunctionNode {
  string name;
  Position position;
  Parameter[] parameters;
  Statement[] body;
  Expression expression; /// Body of a lambda expression
  Scope scope_;
}

// Statements

abstract class Statement {
  Position position;
}

final class ExpressionStatement : Statement {
  Expression expression;
}

final class AssignStatement : Statement {
  Expression[] targets;
  Expression value;
}

final class AugmentedAssignStatement : Statement {
  Expression target;
  BinaryOperator operator;
  Expression value;
}

/// Annotation without a value, only makes the name local
final class DeclarationStatement : Statement {
  Expression target;
}

final class ReturnStatement : Statement {
  Expression value; /// May be null
}

final class RaiseStatement : Statement {
  Expression exception; /// May be null
  Expression cause;     /// May be null
}

final class DeleteStatement : Statement {
  Expression[] targets;
}

final class PassStatement : Statement {
}

final class BreakStatement : Statement {
}

final class ContinueStatement : Statement {
}

/// `global` or `nonlocal`
final class ScopeStatement : Statement {
  bool isGlobal;
  string[] names;
}

final class AssertStatement : Statement {
  Expression condition;
  Expression message; /// May be null
}

struct ImportItem {
  string name;
  string target;
}

final class ImportStatement : Statement {
  string from; /// Null for `import name`
  ImportItem[] items;
}

struct ConditionalBlock {
  Expression condition;
  Statement[] body;
}

final class IfStatement : Statement {
  ConditionalBlock[] branches;
  Statement[] otherwise;
}

final class WhileStatement : Statement {
  Expression condition;
  Statement[] body;
  Statement[] otherwise;
}

final class ForStatement : Statement {
  Expression target;
  Expression iterable;
  Statement[] body;
  Statement[] otherwise;
}

struct ExceptionHandler {
  Position position;
  Expression type; /// Null catches everything
  string name;     /// May be null
  Statement[] body;
}

final class TryStatement : Statement {
  Statement[] body;
  ExceptionHandler[] handlers;
  Statement[] otherwise;
  Statement[] cleanup;
}

final class WithStatement : Statement {
  Expression context;
  Expression target; /// May be null
  Statement[] body;
}

final class FunctionStatement : Statement {
  FunctionNode function_;
  Expression[] decorators;
}

final class ClassStatement : Statement {
  string name;
  Expression[] bases;
  Expression[] decorators;
  Statement[] body;
  Scope scope_;
}

/// Complete program.
final class ProgramTree {
  Statement[] body;
  Scope scope_;
}
