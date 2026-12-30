module uim.compilers.fortran.domain.types.ast;

import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.types.bytecode;
import uim.compilers.fortran.domain.types.position;
import uim.compilers.fortran.domain.types.symbol;
import uim.compilers.fortran.domain.types.value;

@safe:

// Expressions. Types, ranks and the details of references are filled in by the analyzer.

abstract class Expression {
  Position position;
  DataType type;
  int rank;      /// Number of dimensions, 0 for a single value
  int depth = 1; /// Height of the tree, bounded by the parser

  this(Position position) {
    this.position = position;
  }
}

final class Literal : Expression {
  Value value;

  this(Position position, DataType type, Value value) {
    super(position);
    this.type = type;
    this.value = value;
  }
}

/// What a name turned out to mean.
enum ReferenceKind {
  unresolved,
  scalar,
  element,    /// Array element
  wholeArray,
  section,    /// Part of an array such as `a(2:5, 1)`
  intrinsic,
  procedure
}

/// `name`, `name(arguments)`, each optionally followed by a substring range
final class Reference : Expression {
  string name;
  bool hasParentheses;
  Expression[] arguments;
  Range range;            /// Substring, may be null

  ReferenceKind kind;
  Symbol symbol;
  int index;              /// Intrinsic or procedure

  this(Position position, string name) {
    super(position);
    this.name = name;
  }
}

/// `from:to:step` as an argument
final class Range : Expression {
  Expression from; /// May be null
  Expression to;   /// May be null
  Expression step; /// May be null, only for arrays

  this(Position position) {
    super(position);
  }
}

final class Unary : Expression {
  string operator; /// "-" or ".not."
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

/// Implicit conversion between INTEGER and REAL, added by the analyzer
final class Conversion : Expression {
  Expression operand;

  this(Expression operand, DataType type) {
    super(operand.position);
    this.operand = operand;
    this.type = type;
    rank = operand.rank;
  }
}

/// `[a, b, c]` or `(/ a, b, c /)`
final class ArrayConstructor : Expression {
  Expression[] items;

  this(Position position) {
    super(position);
  }
}

/// `(items, variable = from, to, step)` in I/O lists and array constructors
final class ImpliedDo : Expression {
  Expression[] items;
  Reference variable;
  Expression from;
  Expression to;
  Expression step; /// null means 1

  this(Position position) {
    super(position);
  }
}

/// Value the code generator has already stored in a local variable or array
final class Temporary : Expression {
  int slot;

  this(Expression origin, int slot) {
    super(origin.position);
    type = origin.type;
    rank = origin.rank;
    this.slot = slot;
  }
}

// Statements

abstract class Statement {
  Position position;
}

final class Label : Statement {
  string name;
}

final class Assignment : Statement {
  Expression target;
  Expression value;
}

/// PRINT and WRITE
final class Print : Statement {
  Expression format;      /// null for list-directed output
  Expression target;      /// Variable of an internal WRITE, may be null
  bool isUnfinished;      /// ADVANCE='NO'
  Expression[] items;
}

final class Read : Statement {
  bool readsLines;        /// Format '(A)'
  Expression source;      /// Text of an internal READ, may be null
  Expression status;      /// IOSTAT variable, may be null
  Expression[] items;
}

struct IfBranch {
  Expression condition;
  Statement[] statements;
}

final class If : Statement {
  IfBranch[] branches;
  Statement[] otherwise;
}

/// DO with a variable, DO WHILE and endless DO
final class Do : Statement {
  string name;
  Reference variable;   /// null without a loop variable
  Expression from;
  Expression to;
  Expression step;      /// null means 1
  Expression condition; /// DO WHILE, may be null
  Statement[] statements;
  // Jump labels, filled in by the code generator
  int cycleLabel;
  int exitLabel;
}

struct CaseTest {
  bool isRange;
  Expression first; /// null in a range without lower bound
  Expression last;  /// null in a range without upper bound
}

struct CaseBranch {
  bool isDefault;
  CaseTest[] tests;
  Statement[] statements;
}

final class Select : Statement {
  Expression subject;
  CaseBranch[] branches;
}

final class Goto : Statement {
  string target;
}

/// EXIT and CYCLE
final class LoopJump : Statement {
  bool isCycle;
  string name; /// Construct name, null for the innermost loop
  Do loop;     /// Filled in by the analyzer
}

final class Call : Statement {
  Reference procedure;
}

final class Allocate : Statement {
  Position[] positions;
  string[] names;
  Bounds[][] bounds;   /// Empty for DEALLOCATE
  bool isDeallocate;
  Symbol[] symbols;    /// Filled in by the analyzer
}

final class Return : Statement {
}

final class Stop : Statement {
  bool isError;
  Expression code; /// May be null
}

// Program units

struct Bounds {
  Expression lower;   /// null means 1
  Expression upper;
  bool isOpen;        /// `:` or `lower:`
  bool isAssumedSize; /// `*`
}

enum LengthKind {
  unspecified,
  expression,
  assumed, /// LEN=*
  deferred /// LEN=:
}

struct TextLength {
  LengthKind kind;
  Expression value;
}

struct TypeSpec {
  DataType type;
  TextLength length;
}

struct Declaration {
  Position position;
  string name;
  bool hasType; /// False for the PARAMETER statement
  TypeSpec type;
  Bounds[] bounds;
  Intent intent;
  bool isParameter;
  bool isAllocatable;
  bool isSaved;
  Expression initial;
}

enum UnitKind {
  program,
  subroutine,
  function_,
  module_
}

/// USE statement
final class Use {
  Position position;
  string name;
  bool hasOnly;
  string[string] names;  /// Local names and the original ones, from ONLY and renames
  bool[string] renamed;  /// Original names that are only known by their new name
  Unit unit;             /// Filled in by the analyzer
}

/// What a name means in a scope. Both parts are empty if it is unknown.
struct Entity {
  Symbol symbol;
  int procedure = -1;
  bool isAmbiguous;

  bool exists() const pure nothrow @nogc {
    return symbol !is null || procedure >= 0;
  }
}

struct Parameter {
  Position position;
  string name;
}

/// Main program, SUBROUTINE, FUNCTION or MODULE
final class Unit {
  Position position;
  UnitKind kind;
  string name;
  Unit host; /// Program or module that contains the procedure, may be null
  Parameter[] parameters;
  string resultName;
  bool hasResultType;
  TypeSpec resultType;
  bool isImplicitNone;
  bool savesAll;
  Use[] uses;
  bool isPrivate;            /// Names of the module are hidden by default
  bool[string] visibility;   /// Exceptions: true for PUBLIC
  Declaration[] declarations;
  Statement[] statements;

  // Filled in by the analyzer
  Symbol[string] symbols;
  int[string] procedures;    /// Contained procedures
  Entity[string] imports;    /// Names that were already looked up in the used modules
  Symbol[] ordered;     /// Symbols in the order of their declaration
  Symbol[] dummies;     /// One per parameter
  Symbol result;
  int localCount;
  int parameterCount;   /// Scalar parameters
  int arrayParameterCount;
  ArrayLayout[] arrays;
}

/// Parsed source program. The main program has the index 0.
final class ProgramTree {
  Unit[] units;
  Unit[] modules; /// In the order of the source text
}
