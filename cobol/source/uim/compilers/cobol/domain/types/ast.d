module uim.compilers.cobol.domain.types.ast;

import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.types.decimal;
import uim.compilers.cobol.domain.types.position;

@safe:

abstract class Node {
  Position position;
}

// Expressions

abstract class Expression : Node {
}

final class NumberLiteral : Expression {
  Decimal value;
  string text; /// As written
}

final class TextLiteral : Expression {
  string text;
}

/// SPACES, ZEROS, HIGH-VALUES, LOW-VALUES, QUOTES or ALL "text".
final class Figurative : Expression {
  dstring text;
  bool isZero;
}

/// Data item with optional qualifiers, subscripts and reference modification.
final class Reference : Expression {
  string name;
  string[] qualifiers;
  Expression[] subscripts;
  Expression start;  /// null without reference modification
  Expression length; /// null: up to the end
  int field = -1;    /// Set for generated references, which need no lookup
}

/// Intrinsic function. LENGTH OF is stored as LENGTH as well.
final class FunctionCall : Expression {
  string name;
  int external = -1; /// Index of a D function
  Expression[] arguments;
  int option; /// 1: TRIM LEADING, 2: TRIM TRAILING
  Expression start;
  Expression length;
}

final class Negation : Expression {
  Expression operand;
}

final class BinaryExpression : Expression {
  char operator; /// '^' for **
  Expression left;
  Expression right;

  this(char operator, Expression left, Expression right, Position position) {
    this.operator = operator;
    this.left = left;
    this.right = right;
    this.position = position;
  }
}

/// Value that was calculated before and kept in a helper variable.
final class KeptValue : Expression {
  int slot;
  bool isText;
}

// Conditions

abstract class Condition : Node {
}

final class Relation : Condition {
  Comparison comparison;
  Expression left;
  Expression right;

  this(Comparison comparison, Expression left, Expression right, Position position) {
    this.comparison = comparison;
    this.left = left;
    this.right = right;
    this.position = position;
  }
}

final class ClassTest : Condition {
  ClassKind kind;
  Expression operand;
}

/// Condition-name, or the object of an abbreviated relation such as `A = 1 OR 2`.
final class NamedCondition : Condition {
  Expression operand;
  Relation previous; /// null if there is no relation to continue
}

final class Junction : Condition {
  bool isAnd;
  Condition left;
  Condition right;
}

final class Inversion : Condition {
  Condition operand;
}

/// TRUE or FALSE
final class ConstantCondition : Condition {
  bool value;
}

// Statements

abstract class Statement : Node {
}

/// ON SIZE ERROR, ON OVERFLOW, ON EXCEPTION and their opposites.
struct Handlers {
  bool hasFailure;
  Statement[] failure;
  Statement[] success;
}

final class AcceptStatement : Statement {
  Reference target;
  SystemValue source;
  Handlers handlers;
}

struct Receiver {
  Reference target;
  bool isRounded;
}

/// ADD, SUBTRACT, MULTIPLY, DIVIDE, COMPUTE and SET for numbers.
final class ArithmeticStatement : Statement {
  Expression value;
  char operator = '='; /// Combines the receiver with the value, '=' replaces it
  Receiver[] receivers;
  Reference remainder;
  Handlers handlers;
}

struct CallArgument {
  Expression value;
  bool isCopied; /// BY CONTENT
}

final class CallStatement : Statement {
  string name;
  CallArgument[] arguments;
  Reference returning; /// null without RETURNING
  Handlers handlers;
}

final class ContinueStatement : Statement {
}

final class DisplayStatement : Statement {
  Expression[] operands;
  bool hasLineEnding = true;
}

/// Subject or object of EVALUATE. Exactly one member is set, except for ANY.
struct EvaluateItem {
  Expression value;
  Expression last; /// Upper bound of a range
  Condition condition;
  bool isNegated;
}

struct EvaluateBranch {
  EvaluateItem[][] alternatives;
  Statement[] statements;
}

final class EvaluateStatement : Statement {
  EvaluateItem[] subjects;
  EvaluateBranch[] branches;
  Statement[] otherwise;
}

enum ExitKind {
  paragraph,
  section,
  perform,
  performCycle,
  program, /// EXIT PROGRAM, ignored in the main program
  goback
}

final class ExitStatement : Statement {
  ExitKind kind;
}

struct ProcedureName {
  string name;
  string section;
  Position position;
}

final class GoToStatement : Statement {
  ProcedureName[] targets;
  Expression selector; /// null without DEPENDING ON
}

final class IfStatement : Statement {
  Condition condition;
  Statement[] consequent;
  Statement[] alternative;
}

final class InitializeStatement : Statement {
  Reference[] targets;
}

/// BEFORE or AFTER INITIAL
struct InspectLimit {
  Expression mark; /// null if there is no limit
  bool isAfter;
}

struct InspectPhrase {
  InspectKind kind;
  Reference counter;       /// TALLYING
  Expression pattern;      /// null for CHARACTERS
  Expression replacement;  /// REPLACING
  InspectLimit limit;
}

final class InspectStatement : Statement {
  Reference target;
  InspectPhrase[] tallying;
  InspectPhrase[] replacing;
  Expression from; /// CONVERTING, otherwise null
  Expression to;
  InspectLimit limit;
}

final class MoveStatement : Statement {
  Expression source;
  Reference[] targets;
  bool isCorresponding;
}

final class NextSentenceStatement : Statement {
}

struct Varying {
  Reference variable;
  Expression from;
  Expression by;
  Condition until;
}

final class PerformStatement : Statement {
  ProcedureName first; /// The name is empty for an inline PERFORM
  ProcedureName last;
  Statement[] statements;
  Expression times;
  Condition until;
  bool testsAfter;
  Varying[] varying;
}

struct SearchBranch {
  Condition condition;
  Statement[] statements;
}

final class SearchStatement : Statement {
  Reference table;
  Reference varying;
  bool isBinary; /// SEARCH ALL
  Statement[] atEnd;
  SearchBranch[] branches;
}

/// SET condition-name TO TRUE or FALSE
final class SetConditionStatement : Statement {
  Reference[] targets;
  bool value;
}

struct KeyName {
  Reference name;
  bool isDescending;
}

final class SortStatement : Statement {
  Reference table;
  KeyName[] keys;
}

final class StopStatement : Statement {
}

struct StringPart {
  Expression value;
  Expression delimiter; /// null for DELIMITED BY SIZE
}

final class StringStatement : Statement {
  StringPart[] parts;
  Reference target;
  Reference pointer;
  Handlers handlers;
}

struct UnstringDelimiter {
  Expression text;
  bool isAll;
}

struct UnstringTarget {
  Reference target;
  Reference delimiter;
  Reference count;
}

final class UnstringStatement : Statement {
  Expression source;
  UnstringDelimiter[] delimiters;
  UnstringTarget[] targets;
  Reference pointer;
  Reference tally;
  Handlers handlers;
}

// Program structure

struct Sentence {
  Statement[] statements;
}

/// A section, or a paragraph with its sentences.
struct Procedure {
  string name;    /// Empty for sentences in front of the first name
  string section; /// Name of the surrounding section
  bool isSection;
  Position position;
  Sentence[] sentences;
}

/// VALUE of a data item or one entry of a condition-name.
struct ValueRange {
  Expression first;
  Expression last; /// null for a single value
}

enum Usage {
  inherited,
  display,
  binary,
  packed,
  index
}

/// Entry of the DATA DIVISION. The levels are resolved by the layouter.
struct DataEntry {
  Position position;
  int level;
  string name; /// Empty for FILLER
  string picture;
  Usage usage;
  SignKind sign; /// Position of the sign for items with S
  bool isJustified;
  bool isBlankWhenZero;
  string redefines;
  int occurs;
  int minimum;
  Reference size; /// DEPENDING ON
  string[] indexes;
  KeyName[] keys;
  ValueRange[] values;
  Expression falseValue; /// WHEN SET TO FALSE
}

final class ProgramUnit : Node {
  string name;
  DataEntry[] storage;
  DataEntry[] localStorage;
  DataEntry[] linkage;
  Reference[] parameters;
  Procedure[] procedures;
}
