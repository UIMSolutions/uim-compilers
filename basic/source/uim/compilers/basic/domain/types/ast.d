module uim.compilers.basic.domain.types.ast;

import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.types.bytecode;
import uim.compilers.basic.domain.types.position;

@safe:

// Expressions. `type` and the reference details are filled in by the analyzer.

abstract class Expression {
  Position position;
  DataType type;
  int depth = 1; /// Height of the tree, bounded by the parser

  this(Position position) {
    this.position = position;
  }
}

final class NumberLiteral : Expression {
  double value;

  this(Position position, double value) {
    super(position);
    this.value = value;
  }
}

final class TextLiteral : Expression {
  string value;

  this(Position position, string value) {
    super(position);
    this.value = value;
    type = DataType.text;
  }
}

/// What a name turned out to mean.
enum ReferenceKind {
  unresolved,
  scalar,
  element,    /// Array element
  wholeArray, /// `name()` passed to a procedure
  builtin,
  procedure,
  constant
}

/// `name` or `name(arguments)`
final class Reference : Expression {
  string name;
  bool hasParentheses;
  Expression[] arguments;

  ReferenceKind kind;
  bool isLocal;
  int index;                 /// Slot, built-in or procedure index
  Expression constantValue;

  this(Position position, string name) {
    super(position);
    this.name = name;
  }
}

final class Unary : Expression {
  string operator; /// "-" or "NOT"
  Expression operand;

  this(Position position, string operator, Expression operand) {
    super(position);
    this.operator = operator;
    this.operand = operand;
    depth = operand.depth + 1;
  }
}

final class Binary : Expression {
  string operator;
  Expression left;
  Expression right;

  this(Position position, string operator, Expression left, Expression right) {
    super(position);
    this.operator = operator;
    this.left = left;
    this.right = right;
    depth = (left.depth > right.depth ? left.depth : right.depth) + 1;
  }
}

// Statements

abstract class Statement {
  Position position;

  /// Nested statement lists.
  Statement[][] blocks() {
    return null;
  }
}

final class Label : Statement {
  string name;
}

final class Assignment : Statement {
  Reference target;
  Expression value;
}

struct Bounds {
  Expression lower; /// null means 0
  Expression upper;
}

struct Declaration {
  Position position;
  string name;
  bool hasType;
  DataType type;
  bool isArray;
  Bounds[] bounds;
  // Filled in by the analyzer
  int slot;
  bool isLocal;
}

final class Dim : Statement {
  bool isShared;
  bool isRedim;
  Declaration[] declarations;
}

/// SHARED statement inside of a procedure
final class SharedNames : Statement {
  Declaration[] declarations;
}

final class ConstantDefinition : Statement {
  string name;
  Expression value;
}

enum PrintItemKind {
  expression,
  zone,      /// ,
  separator, /// ;
  tab,
  spaces
}

struct PrintItem {
  PrintItemKind kind;
  Expression expression;
}

final class Print : Statement {
  PrintItem[] items;
}

final class Input : Statement {
  string prompt;
  bool isLineInput;
  Reference[] targets;
}

struct IfBranch {
  Expression condition;
  Statement[] statements;
}

final class If : Statement {
  IfBranch[] branches;
  Statement[] otherwise;

  override Statement[][] blocks() {
    Statement[][] result;
    foreach (branch; branches) {
      result ~= branch.statements;
    }
    return result ~ otherwise;
  }
}

final class For : Statement {
  Reference variable;
  Expression from;
  Expression to;
  Expression step; /// null means 1
  Statement[] statements;

  override Statement[][] blocks() {
    return [statements];
  }
}

enum LoopTest {
  none,
  whileTrue,
  untilTrue
}

/// DO ... LOOP and WHILE ... WEND
final class Loop : Statement {
  bool isWhile;
  LoopTest before;
  LoopTest after;
  Expression condition;
  Statement[] statements;

  override Statement[][] blocks() {
    return [statements];
  }
}

struct CaseTest {
  bool isRange;
  string operator; /// Comparison for single values
  Expression first;
  Expression last;
}

struct CaseBranch {
  CaseTest[] tests; /// Empty for CASE ELSE
  Statement[] statements;
}

final class Select : Statement {
  Expression subject;
  CaseBranch[] branches;

  override Statement[][] blocks() {
    Statement[][] result;
    foreach (branch; branches) {
      result ~= branch.statements;
    }
    return result;
  }
}

/// GOTO and GOSUB, optionally selected by ON
final class Jump : Statement {
  bool isGosub;
  Expression selector; /// null for an unconditional jump
  string[] targets;
}

final class GosubReturn : Statement {
}

final class Exit : Statement {
  string what; /// FOR, DO, WHILE, SUB or FUNCTION
}

final class ProcedureCall : Statement {
  Reference procedure;
}

final class Data : Statement {
  DataItem[] items;
}

final class Read : Statement {
  Reference[] targets;
}

final class Restore : Statement {
  string target; /// null restarts at the first item
}

final class Swap : Statement {
  Reference left;
  Reference right;
}

final class Randomize : Statement {
  Expression seed; /// null uses the clock
}

final class Stop : Statement {
}

final class End : Statement {
}

struct Parameter {
  Position position;
  string name;
  DataType type;
  bool isArray;
}

final class ProcedureDefinition {
  Position position;
  string name;
  bool isFunction;
  DataType type;
  Parameter[] parameters;
  Statement[] statements;
}

/// Parsed source program
final class ProgramTree {
  Statement[] statements;
  ProcedureDefinition[] procedures;
}
