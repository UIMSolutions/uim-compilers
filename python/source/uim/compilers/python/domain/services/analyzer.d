module uim.compilers.python.domain.services.analyzer;

import std.algorithm : canFind;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.builtins;
import uim.compilers.python.domain.services.modules;
import uim.compilers.python.domain.types;

@safe:

/// Finds out where every variable lives and reports misplaced statements.
struct Analyzer {
  private ProgramTree _tree;
  private DiagnosticBag _diagnostics;
  private Scope _scope;
  private int _loops;

  this(ProgramTree tree, DiagnosticBag diagnostics) {
    _tree = tree;
    _diagnostics = diagnostics;
  }

  /// Attach a scope to every function, class and comprehension.
  void analyze() {
    _tree.scope_ = new Scope(ScopeKind.module_, "<module>", null);
    _scope = _tree.scope_;
    visit(_tree.body);
    resolve(_tree.scope_);
    assignSlots(_tree.scope_);
    if (!_diagnostics.hasErrors) {
      bool[string] globals;
      collectGlobals(_tree.scope_, globals);
      reportUndefined(_tree.scope_, globals);
    }
  }

  // Statements

  private void visit(Statement[] statements) {
    foreach (statement; statements) {
      visit(statement);
    }
  }

  private void visitLoop(Statement[] body) {
    _loops++;
    visit(body);
    _loops--;
  }

  private void visit(Statement statement) {
    const position = statement.position;
    if (auto expression = cast(ExpressionStatement) statement) {
      visit(expression.expression);
    } else if (auto assign = cast(AssignStatement) statement) {
      visit(assign.value);
      foreach (target; assign.targets) {
        bind(target);
      }
    } else if (auto augmented = cast(AugmentedAssignStatement) statement) {
      visit(augmented.target);
      visit(augmented.value);
      bind(augmented.target);
    } else if (auto declaration = cast(DeclarationStatement) statement) {
      bind(declaration.target);
    } else if (auto return_ = cast(ReturnStatement) statement) {
      if (_scope.kind != ScopeKind.function_) {
        _diagnostics.error(position, "'return' outside of a function");
      }
      visit(return_.value);
    } else if (auto raise = cast(RaiseStatement) statement) {
      visit(raise.exception);
      visit(raise.cause);
    } else if (auto delete_ = cast(DeleteStatement) statement) {
      foreach (target; delete_.targets) {
        bind(target);
      }
    } else if (cast(BreakStatement) statement) {
      if (_loops == 0) {
        _diagnostics.error(position, "'break' outside of a loop");
      }
    } else if (cast(ContinueStatement) statement) {
      if (_loops == 0) {
        _diagnostics.error(position, "'continue' outside of a loop");
      }
    } else if (auto declared = cast(ScopeStatement) statement) {
      visitDeclaration(declared);
    } else if (auto assertion = cast(AssertStatement) statement) {
      visit(assertion.condition);
      visit(assertion.message);
    } else if (auto import_ = cast(ImportStatement) statement) {
      visitImport(import_);
    } else if (auto if_ = cast(IfStatement) statement) {
      foreach (branch; if_.branches) {
        visit(branch.condition);
        visit(branch.body);
      }
      visit(if_.otherwise);
    } else if (auto while_ = cast(WhileStatement) statement) {
      visit(while_.condition);
      visitLoop(while_.body);
      visit(while_.otherwise);
    } else if (auto for_ = cast(ForStatement) statement) {
      visit(for_.iterable);
      bind(for_.target);
      visitLoop(for_.body);
      visit(for_.otherwise);
    } else if (auto try_ = cast(TryStatement) statement) {
      visit(try_.body);
      foreach (handler; try_.handlers) {
        visit(handler.type);
        if (handler.name.length) {
          bind(handler.name, handler.position);
        }
        visit(handler.body);
      }
      visit(try_.otherwise);
      visit(try_.cleanup);
    } else if (auto with_ = cast(WithStatement) statement) {
      visit(with_.context);
      if (with_.target !is null) {
        bind(with_.target);
      }
      visit(with_.body);
    } else if (auto function_ = cast(FunctionStatement) statement) {
      foreach (decorator; function_.decorators) {
        visit(decorator);
      }
      visit(function_.function_);
      bind(function_.function_.name, position);
    } else if (auto class_ = cast(ClassStatement) statement) {
      visitClass(class_);
    }
  }

  private void visitDeclaration(ScopeStatement statement) {
    foreach (name; statement.names) {
      if (_scope.kind == ScopeKind.module_) {
        if (!statement.isGlobal) {
          _diagnostics.error(statement.position, "'nonlocal' outside of a function");
        }
        continue;
      }
      if (auto known = _scope.find(name)) {
        if (known.isParameter) {
          _diagnostics.error(statement.position, "'" ~ name ~ "' is already a parameter");
        } else if (known.isGlobal != statement.isGlobal || known.isNonlocal == statement.isGlobal) {
          _diagnostics.error(statement.position, "'" ~ name ~ "' is used before its declaration");
        }
      }
      auto symbol = _scope.use(name, statement.position);
      symbol.isGlobal = statement.isGlobal;
      symbol.isNonlocal = !statement.isGlobal;
    }
  }

  private void visitImport(ImportStatement statement) {
    if (statement.from.length) {
      if (!isModule(statement.from)) {
        _diagnostics.error(statement.position, "Module '" ~ statement.from ~ "' is not available");
      }
      foreach (item; statement.items) {
        bind(item.target, statement.position);
      }
      return;
    }
    foreach (item; statement.items) {
      if (!isModule(item.name)) {
        _diagnostics.error(statement.position, "Module '" ~ item.name ~ "' is not available");
      }
      bind(item.target, statement.position);
    }
  }

  private void visitClass(ClassStatement statement) {
    foreach (decorator; statement.decorators) {
      visit(decorator);
    }
    foreach (base; statement.bases) {
      visit(base);
    }
    statement.scope_ = new Scope(ScopeKind.class_, statement.name, _scope);
    inScope(statement.scope_, { visit(statement.body); });
    bind(statement.name, statement.position);
  }

  private void visit(FunctionNode node) {
    foreach (parameter; node.parameters) {
      visit(parameter.defaultValue);
    }
    node.scope_ = new Scope(ScopeKind.function_, node.name, _scope);
    inScope(node.scope_, {
      foreach (parameter; node.parameters) {
        auto symbol = _scope.use(parameter.name, parameter.position);
        symbol.isParameter = true;
        symbol.isBound = true;
      }
      visit(node.body);
      visit(node.expression);
    });
  }

  private void inScope(Scope inner, scope void delegate() @safe action) {
    auto outer = _scope;
    const loops = _loops;
    _scope = inner;
    _loops = 0;
    action();
    _scope = outer;
    _loops = loops;
  }

  // Names

  private void bind(string name, Position position) {
    _scope.use(name, position).isBound = true;
  }

  private void bind(Expression target) {
    if (auto name = cast(NameExpression) target) {
      bind(name.name, name.position);
    } else if (auto sequence = cast(SequenceExpression) target) {
      foreach (item; sequence.items) {
        bind(item);
      }
    } else if (auto starred = cast(StarredExpression) target) {
      bind(starred.value);
    } else {
      visit(target);
    }
  }

  // Expressions

  private void visit(Expression expression) {
    if (expression is null || cast(ConstantExpression) expression) {
      return;
    }
    if (auto name = cast(NameExpression) expression) {
      _scope.use(name.name, name.position);
    } else if (auto binary = cast(BinaryExpression) expression) {
      visit(binary.left);
      visit(binary.right);
    } else if (auto call = cast(CallExpression) expression) {
      visit(call.callee);
      foreach (argument; call.arguments) {
        visit(argument.value);
      }
    } else if (auto attribute = cast(AttributeExpression) expression) {
      visit(attribute.object);
    } else if (auto index = cast(IndexExpression) expression) {
      visit(index.object);
      visit(index.index);
    } else if (auto unary = cast(UnaryExpression) expression) {
      visit(unary.operand);
    } else if (auto compare = cast(CompareExpression) expression) {
      visit(compare.first);
      foreach (operand; compare.operands) {
        visit(operand);
      }
    } else if (auto logical = cast(LogicalExpression) expression) {
      foreach (operand; logical.operands) {
        visit(operand);
      }
    } else if (auto conditional = cast(ConditionalExpression) expression) {
      visit(conditional.condition);
      visit(conditional.whenTrue);
      visit(conditional.whenFalse);
    } else if (auto slice = cast(SliceExpression) expression) {
      visit(slice.start);
      visit(slice.stop);
      visit(slice.step);
    } else if (auto starred = cast(StarredExpression) expression) {
      visit(starred.value);
    } else if (auto sequence = cast(SequenceExpression) expression) {
      foreach (item; sequence.items) {
        visit(item);
      }
    } else if (auto dictionary = cast(DictionaryExpression) expression) {
      foreach (i, value; dictionary.values) {
        visit(dictionary.keys[i]);
        visit(value);
      }
    } else if (auto joined = cast(JoinedTextExpression) expression) {
      foreach (part; joined.parts) {
        visit(part);
      }
    } else if (auto formatted = cast(FormattedExpression) expression) {
      visit(formatted.value);
      visit(formatted.format);
    } else if (auto lambda = cast(LambdaExpression) expression) {
      visit(lambda.function_);
    } else if (auto comprehension = cast(ComprehensionExpression) expression) {
      visitComprehension(comprehension);
    } else if (auto yield = cast(YieldExpression) expression) {
      if (_scope.kind != ScopeKind.function_ || _scope.isComprehension) {
        _diagnostics.error(yield.position, "'yield' outside of a function");
      }
      _scope.isGenerator = true;
      visit(yield.value);
    } else if (auto named = cast(NamedExpression) expression) {
      if (_scope.isComprehension) {
        _diagnostics.error(named.position, "':=' is not supported in comprehensions");
      }
      visit(named.value);
      bind(named.target);
    } else {
      assert(false, "unknown expression");
    }
  }

  /// A comprehension is a function whose only parameter is its first iterable.
  private void visitComprehension(ComprehensionExpression comprehension) {
    visit(comprehension.clauses[0].iterable);
    const isGenerator = comprehension.kind == ValueKind.iterator;
    comprehension.scope_ = new Scope(ScopeKind.function_, isGenerator ? "<genexpr>" : "<comprehension>", _scope);
    comprehension.scope_.isGenerator = isGenerator;
    comprehension.scope_.isComprehension = true;
    inScope(comprehension.scope_, {
      auto parameter = _scope.use(".0", comprehension.position);
      parameter.isParameter = true;
      parameter.isBound = true;
      foreach (i, clause; comprehension.clauses) {
        if (i > 0) {
          visit(clause.iterable);
        }
        bind(clause.target);
        foreach (condition; clause.conditions) {
          visit(condition);
        }
      }
      visit(comprehension.key);
      visit(comprehension.value);
    });
  }

  // Resolution

  private void resolve(Scope current) {
    if (current.kind != ScopeKind.module_) {
      foreach (symbol; current.symbols) {
        if (symbol.isGlobal || (symbol.isBound && !symbol.isNonlocal && current.kind == ScopeKind.function_)) {
          continue;
        }
        auto owner = findOwner(current.parent, symbol.name);
        if (owner !is null) {
          capture(current, owner, symbol.name);
        } else if (symbol.isNonlocal) {
          _diagnostics.error(symbol.position, "No surrounding function has a variable '" ~ symbol.name ~ "'");
        }
      }
    }
    foreach (child; current.children) {
      resolve(child);
    }
  }

  /// Closest function that owns the variable. Class bodies are skipped.
  private static Scope findOwner(Scope candidate, string name) {
    for (; candidate !is null; candidate = candidate.parent) {
      if (candidate.kind != ScopeKind.function_) {
        continue;
      }
      auto symbol = candidate.find(name);
      if (symbol !is null && symbol.isGlobal) {
        return null;
      }
      if (symbol !is null && symbol.isBound && !symbol.isNonlocal) {
        return candidate;
      }
    }
    return null;
  }

  private static void capture(Scope user, Scope owner, string name) {
    if (!owner.captured.canFind(name)) {
      owner.captured ~= name;
    }
    for (auto current = user; current !is owner; current = current.parent) {
      if (current.free.canFind(name)) {
        break;
      }
      current.free ~= name;
    }
  }

  private static void assignSlots(Scope current) {
    foreach (name; current.captured) {
      current.cells[name] = cast(int) current.cells.length;
    }
    foreach (name; current.free) {
      current.cells[name] = cast(int) current.cells.length;
    }
    if (current.kind == ScopeKind.function_) {
      // The first locals are the parameters, which come in the order of the call.
      // See CodeGenerator.layoutParameters for the exact places.
      foreach (symbol; current.symbols) {
        if (symbol.isBound && !symbol.isGlobal && !symbol.isNonlocal && (symbol.isParameter || symbol.name !in current.cells)) {
          current.locals[symbol.name] = cast(int) current.locals.length;
        }
      }
    }
    foreach (child; current.children) {
      assignSlots(child);
    }
  }

  // Warnings

  private static void collectGlobals(Scope current, ref bool[string] globals) {
    foreach (symbol; current.symbols) {
      if (symbol.isBound && (current.kind == ScopeKind.module_ || symbol.isGlobal)) {
        globals[symbol.name] = true;
      }
    }
    foreach (child; current.children) {
      collectGlobals(child, globals);
    }
  }

  private void reportUndefined(Scope current, const bool[string] globals) {
    foreach (symbol; current.symbols) {
      if (current.storageOf(symbol.name) == Storage.global && symbol.name !in globals && !isBuiltin(symbol.name)) {
        _diagnostics.warning(symbol.position, "Name '" ~ symbol.name ~ "' is not defined");
      }
    }
    foreach (child; current.children) {
      reportUndefined(child, globals);
    }
  }
}
