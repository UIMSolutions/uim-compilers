module uim.compilers.java.domain.types.ast;

import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.types.constant;
import uim.compilers.java.domain.types.position;
import uim.compilers.java.domain.types.symbols;

@safe:

/// Type as written in the source.
final class TypeNode {
  Position position;
  TypeKind kind;          /// Primitive kind, void_, class_, wildcard, or any for `var`
  string[] names;         /// Parts of a class name
  TypeNode[] arguments;
  bool isDiamond;         /// `<>`
  int dimensions;
  TypeNode bound;         /// Of wildcards
  bool isSuper;
  TypeNode[] others;      /// Further bounds of a type parameter or alternatives of a catch clause
}

final class TypeParameterNode {
  Position position;
  string name;
  TypeNode[] bounds;
}

// Expressions. The analyzer fills in `type`, `constant` and the symbols.

abstract class Expression {
  Position position;
  Type type;
  Constant constant;
  ushort depth = 1; /// Nested expressions, limited by the parser
}

final class LiteralExpression : Expression {
  bool isNull;
}

/// Simple name: variable, field or class.
final class NameExpression : Expression {
  string name;
  LocalSymbol local;
  FieldSymbol field;
  ClassSymbol site;       /// Class whose instance has the field
  ClassSymbol classSymbol; /// The name stands for a class
  bool isUnfinishedClass; /// Part of a longer qualified name such as java.util
}

final class FieldExpression : Expression {
  Expression target;
  string name;
  FieldSymbol field;
  ClassSymbol classSymbol;
  bool isLength; /// Of an array
}

final class CallExpression : Expression {
  Expression target;     /// Null for simple names
  bool isSuperCall;      /// super.name(...) or Interface.super.name(...)
  TypeNode[] typeArguments;
  string name;           /// "this" and "super" for constructor calls
  Expression[] arguments;
  MethodSymbol method;
  ClassSymbol site;      /// Class whose instance is the implicit receiver
  Type[] thrown;
  bool isVariadicCall;   /// The last arguments have to be packed into an array
  bool isArrayClone;
}

final class NewExpression : Expression {
  Expression outer;      /// outer.new Inner()
  TypeNode typeNode;
  Expression[] arguments;
  ClassDeclaration body_;
  ClassSymbol classSymbol;
  MethodSymbol constructor;
  Type[] thrown;
  bool isVariadicCall;
  string enumName;       /// Of enum constants
  int enumOrdinal;
}

final class NewArrayExpression : Expression {
  TypeNode elementNode;
  Expression[] sizes;
  int extraDimensions;
  ArrayExpression initializer;
}

/// `{1, 2, 3}`
final class ArrayExpression : Expression {
  Expression[] elements;
}

final class UnaryExpression : Expression {
  UnaryOperator operator;
  Expression operand;
}

final class BinaryExpression : Expression {
  BinaryOperator operator;
  Expression left;
  Expression right;
  Type operandType; /// Common type of the operands after their promotion
}

final class AssignExpression : Expression {
  BinaryOperator operator; /// Of compound assignments
  Expression target;
  Expression value;
  Type operandType;
}

final class ConditionalExpression : Expression {
  Expression condition;
  Expression whenTrue;
  Expression whenFalse;
}

final class InstanceOfExpression : Expression {
  Expression operand;
  TypeNode typeNode;
  Type tested;
  string name; /// Pattern variable or null
  bool isFinal;
  LocalSymbol local;
}

final class CastExpression : Expression {
  TypeNode typeNode;
  Expression operand;
}

final class IndexExpression : Expression {
  Expression array;
  Expression index;
}

final class ThisExpression : Expression {
  TypeNode qualifier;
  bool isSuper; /// `super` in front of a field
  ClassSymbol site;
}

final class ClassLiteralExpression : Expression {
  TypeNode typeNode;
  Type literalType;
}

final class LambdaHolder : Holder {
  LambdaExpression lambda;
}

final class LambdaExpression : Expression {
  ParameterNode[] parameters;
  bool hasTypes;
  Expression expression; /// Or a block
  BlockStatement block;
  LambdaHolder holder;
  FunctionContext context;
  LocalSymbol[] locals;
  MethodSymbol implemented;  /// Method of the functional interface
  Type[] parameterTypes;
  Type returnType;
  Type[] exceptions;
}

/// `Type::method`. The analyzer replaces it by a lambda.
final class ReferenceExpression : Expression {
  Expression target;
  TypeNode typeNode; /// Instead of a target if it can only be a type
  string name;       /// "new" for constructors
  LambdaExpression lambda;
  LocalSymbol receiver; /// Holds the value of a target that is only evaluated once
}

final class SwitchExpression : Expression {
  SwitchBody body_;
}

// Statements

abstract class Statement {
  Position position;
}

final class BlockStatement : Statement {
  Statement[] statements;
  Position end;
}

final class VariableStatement : Statement {
  TypeNode typeNode;
  string name;
  bool isFinal;
  Expression initializer;
  LocalSymbol local;
}

final class ClassStatement : Statement {
  ClassDeclaration declaration;
}

final class ExpressionStatement : Statement {
  Expression expression;
}

final class IfStatement : Statement {
  Expression condition;
  Statement whenTrue;
  Statement whenFalse;
}

/// `while` and `do`
final class WhileStatement : Statement {
  Expression condition;
  Statement body_;
  bool isDoWhile;
}

final class ForStatement : Statement {
  Statement[] initializers;
  Expression condition;
  Expression[] updates;
  Statement body_;
}

final class ForEachStatement : Statement {
  TypeNode typeNode;
  string name;
  bool isFinal;
  Expression iterable;
  Statement body_;
  LocalSymbol local;
  Type elementType;
  MethodSymbol iterator, hasNext, next; /// Null for arrays
}

final class ReturnStatement : Statement {
  Expression value;
}

final class YieldStatement : Statement {
  Expression value;
  SwitchBody target;
}

/// `break` and `continue`
final class JumpStatement : Statement {
  bool isContinue;
  string label;
  Statement target;
}

final class LabeledStatement : Statement {
  string label;
  Statement body_;
}

final class ThrowStatement : Statement {
  Expression value;
}

final class CatchClause {
  Position position;
  TypeNode typeNode;
  Type[] types;
  string name;
  LocalSymbol local;
  BlockStatement body_;
}

final class TryStatement : Statement {
  Statement[] resources; /// Variable declarations or expressions
  BlockStatement body_;
  CatchClause[] catches;
  BlockStatement finally_;
  MethodSymbol close;    /// AutoCloseable.close()
  Type[] closeExceptions;
}

final class AssertStatement : Statement {
  Expression condition;
  Expression message;
}

/// One `case` label group with its statements.
final class SwitchCase {
  Position position;
  Expression[] labels;
  bool hasDefault;
  bool hasNull;
  TypeNode patternNode;
  Type patternType;
  string patternName;
  LocalSymbol local;
  Expression guard;
  FieldSymbol[] constants; /// Of enum labels
  Statement[] statements;
  Expression result; /// `case x -> expression`
}

/// Shared by the statement and the expression.
final class SwitchBody {
  Position position;
  Expression subject;
  SwitchCase[] cases;
  bool isArrow;
  bool isExpression;
  bool isExhaustive;  /// Covers all values without a default
  bool hasPatterns;
  Type type;          /// Of the result
  Position end;
}

final class SwitchStatement : Statement {
  SwitchBody body_;
}

/// Calls the surrounding instance initializers, created by the analyzer.
final class SynchronizedStatement : Statement {
  Expression lock;
  BlockStatement body_;
}

// Declarations

final class ParameterNode {
  Position position;
  TypeNode typeNode; /// Null in lambdas without types
  string name;
  bool isFinal;
}

abstract class Member {
  Position position;
  uint modifiers;
}

final class MethodDeclaration : Member {
  string name;
  bool isConstructor;
  bool isCompact; /// Record constructor without parameter list
  TypeParameterNode[] typeParameters;
  TypeNode returnType;
  ParameterNode[] parameters;
  bool isVariadic;
  TypeNode[] exceptions;
  BlockStatement body_;
  LocalSymbol[] locals; /// Parameters
  FunctionContext context;
}

final class FieldDeclaration : Member {
  TypeNode typeNode;
  string name;
  Expression initializer;
  FieldSymbol symbol;
}

final class InitializerDeclaration : Member {
  BlockStatement body_;
}

final class ClassDeclaration : Member {
  ClassKind kind;
  string name;
  TypeParameterNode[] typeParameters;
  TypeNode superclass;
  TypeNode[] interfaces;
  TypeNode[] permits;
  ParameterNode[] components; /// Of records
  Member[] members;           /// Fields and initializers in textual order, methods and classes
  FieldDeclaration[] enumConstants;
  ClassSymbol symbol;
  Position end;
}

/// Everything in a source file.
final class SourceTree {
  ImportNode[] imports;
  ClassDeclaration[] classes;
}

struct ImportNode {
  Position position;
  string[] names;
  bool isStatic;
  bool isWildcard;
}
