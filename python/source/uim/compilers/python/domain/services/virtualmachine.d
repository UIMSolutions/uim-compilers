module uim.compilers.python.domain.services.virtualmachine;

import std.array : Appender;
import std.conv : to;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.services.attributes;
import uim.compilers.python.domain.services.builtins;
import uim.compilers.python.domain.services.conversions;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.formatting;
import uim.compilers.python.domain.services.iterators;
import uim.compilers.python.domain.services.modules;
import uim.compilers.python.domain.services.natives;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.services.operators;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.subscripts;
import uim.compilers.python.domain.types;

@safe:

/// Connects a running program to its surroundings.
struct MachineHost {
  void delegate(const(char)[] text) @safe write;
  bool delegate(out string line) @safe readLine; /// Returns false at the end of the input
  double delegate() @safe secondsSinceEpoch;
  void delegate() @safe checkpoint; /// Called regularly, may throw to abort the program
}

/// Activation of a function, class body or module.
final class Frame {
  private struct Handler {
    int address;
    size_t top;
  }

  Code code;
  FunctionObject callee;
  Value[] slots; /// Locals, followed by the operand stack
  size_t top;
  CellObject[] cells;
  int address;
  private Handler[] _handlers;
  private size_t _handlerCount;
  ClassObject namespace; /// Class that is being created
  Value result;          /// Replaces the return value if it is defined, for constructors

  void visit(scope Visitor visitor) {
    foreach (value; slots[0 .. top]) {
      visitor(value);
    }
    foreach (cell; cells) {
      visitor(cell.value);
    }
    if (namespace !is null) {
      visitor(Value(namespace));
    }
    if (callee !is null) {
      visitor(Value(callee));
    }
    visitor(result);
  }

  private void push(Value value) {
    if (top == slots.length) {
      slots.length = slots.length * 2 + 8;
    }
    slots[top++] = value;
  }

  private Value pop() {
    return slots[--top];
  }

  private ref Value peek(size_t depth = 0) return {
    return slots[top - 1 - depth];
  }
}

/// Function call that can be interrupted by `yield`.
final class GeneratorObject : IteratorObject {
  private VirtualMachine _machine;
  private Frame _frame; /// Null after the end
  private bool _isStarted;
  private bool _isRunning;

  this(VirtualMachine machine, Frame frame) {
    _machine = machine;
    _frame = frame;
  }

  override string typeName() const { return "generator"; }

  override size_t cells() const { return 8 + (_frame is null ? 0 : _frame.slots.length); }

  override void visit(scope Visitor visitor) {
    if (_frame !is null) {
      _frame.visit(visitor);
    }
    visitor(result);
  }

  override bool next(out Value value) {
    return resume(Value.none, null, value);
  }

  /// Continue with the value of the `yield` expression, or with an exception.
  bool resume(Value sent, RaisedException error, out Value value) {
    if (_isRunning) {
      throw valueError("generator already executing");
    }
    if (_frame is null) {
      if (error !is null) {
        throw error;
      }
      result = Value.none;
      return false;
    }
    if (!_isStarted) {
      if (error !is null) {
        _frame = null;
        throw error;
      }
      if (!sent.isNone) {
        throw typeError("can't send non-None value to a just-started generator");
      }
    } else if (error is null) {
      _frame.push(sent);
    }
    _isStarted = true;
    _isRunning = true;
    scope (exit) _isRunning = false;
    scope (failure) _frame = null;
    bool isFinished;
    value = _machine.resume(_frame, error, isFinished);
    if (isFinished) {
      _frame = null;
      result = value;
      return false;
    }
    return true;
  }
}

/// Executes bytecode inside of a sandbox. Every run needs a new instance.
final class VirtualMachine {
  private enum checkpointInterval = 65_536;
  private enum outputBufferSize = 8192;
  private enum maxPooledFrames = 64;

  /// Nested runs of the machine and recursive operations use the stack of the host.
  private enum maxNativeDepth = 200;

  private Bytecode _program;
  private ExecutionLimits _limits;
  private MachineHost _host;

  private Value[] _globals;
  private Value[] _builtins; /// Built-in value of every global name
  private Frame _frame;
  // Appending to and shortening arrays is slow, so the stacks have a separate length
  private Frame[] _frames;
  private size_t _depth;
  private Frame[maxPooledFrames] _pool;
  private size_t _pooled;
  private int _nativeDepth;
  private Value[string] _modules;

  private ulong _steps;
  private ulong _nextCheckpoint;
  private size_t _allocated; /// Cells since the last memory check, plus the ones alive at that time
  private uint _mark;
  private size_t _outputBytes;
  private Appender!(char[]) _buffer;

  HeapObject[] printing;                  /// Containers whose text is being created
  Value[string][ValueKind.max + 1] methodCache;
  ulong randomState;
  private size_t _nextIdentity;
  private size_t[HeapObject] _identities;

  this(Bytecode program, ExecutionLimits limits, MachineHost host) {
    _program = program;
    _limits = limits;
    _host = host;
  }

  /// Number of executed steps.
  ulong steps() const {
    return _steps;
  }

  /**
   * Execute the program until it ends.
   *
   * Throws: PythonRuntimeException with the source line, or
   *         LimitExceededException when the sandbox stops the program.
   */
  ExecutionStatus run() {
    scope (exit) flush();
    try {
      _globals.length = _program.globals.length;
      foreach (name; _program.globals) {
        _builtins ~= findBuiltin(name);
      }
      randomState = cast(ulong)(secondsSinceEpoch * 1000) ^ 0x5DEECE66D;
      scheduleCheckpoint();
      push(createFrame(_program.main, null));
      execute(0);
      return ExecutionStatus.completed;
    } catch (RaisedException error) {
      auto value = error.value;
      if (value.type.name == "SystemExit") {
        if (value.arguments.length && value.arguments[0].isText) {
          print(value.arguments[0].as!TextObject.text ~ "\n");
        }
        return ExecutionStatus.stopped;
      }
      throw new PythonRuntimeException(describe(value), value.line);
    } catch (PythonRuntimeException error) {
      if (error.sourceLine == 0) {
        error.sourceLine = currentLine;
      }
      throw error;
    }
  }

  private string describe(ExceptionObject value) {
    string text;
    try {
      text = this.toText(Value(value));
    } catch (RaisedException) {
      text = "<exception without a readable message>";
    }
    return text.length ? value.type.name ~ ": " ~ text : value.type.name;
  }

  private uint currentLine() const {
    return _frame !is null && _frame.address > 0 ? _frame.code.lines[_frame.address - 1] : 0;
  }

  // Resources

  /// Count additional steps for operations whose duration depends on the size of their operands.
  void charge(ulong steps) {
    _steps += steps;
    if (_steps >= _nextCheckpoint) {
      checkpoint();
    }
  }

  private void checkpoint() {
    if (_steps > _limits.maxSteps) {
      throw new LimitExceededException("The program executed too many steps");
    }
    if (_host.checkpoint !is null) {
      _host.checkpoint();
    }
    scheduleCheckpoint();
  }

  private void scheduleCheckpoint() {
    _nextCheckpoint = _limits.maxSteps - _steps < checkpointInterval ? _limits.maxSteps + 1 : _steps + checkpointInterval;
    if (_nextCheckpoint == 0) {
      _nextCheckpoint = ulong.max;
    }
  }

  /// Account for new memory in units of one value.
  void allocate(size_t cells) {
    _allocated += cells;
    // Finding out what is still in use is expensive, so only do it from time to time
    if (_allocated > _limits.maxCells * 2) {
      if (cells > _limits.maxCells) {
        throw new LimitExceededException("The program uses too much memory");
      }
      _allocated = cells + measureLiveCells();
      if (_allocated > _limits.maxCells) {
        throw new LimitExceededException("The program uses too much memory");
      }
    }
  }

  private size_t measureLiveCells() {
    _mark = nextMark();
    size_t total;
    HeapObject[] pending;
    void visit(Value value) @safe {
      auto object = value.object;
      if (object !is null && object.mark != _mark) {
        object.mark = _mark;
        total += object.cells;
        pending ~= object;
      }
    }
    foreach (value; _globals) {
      visit(value);
    }
    foreach (frame; _frames[0 .. _depth]) {
      total += frame.slots.length;
      frame.visit(&visit);
    }
    foreach (object; printing) {
      visit(Value(object));
    }
    while (pending.length) {
      auto object = pending[$ - 1];
      pending.length--;
      (() @trusted => pending.assumeSafeAppend())();
      object.visit(&visit);
    }
    charge(total / 8);
    return total;
  }

  /// Machines share the built-in classes, so every measurement needs its own mark.
  private static uint nextMark() {
    static uint counter;
    return ++counter;
  }

  /// Text value within the limits of the sandbox.
  Value text(string content) {
    checkTextSize(content.length);
    allocate(3 + content.length / Value.sizeof);
    return Value(new TextObject(content));
  }

  void checkTextSize(size_t bytes) {
    if (bytes > _limits.maxTextBytes) {
      throw new LimitExceededException("The string is too long");
    }
  }

  Value list(Value[] items) {
    allocate(3 + items.length);
    return Value(new ListObject(items));
  }

  Value tuple(Value[] items) {
    allocate(3 + items.length);
    return Value(new TupleObject(items));
  }

  /// Run a recursive operation of the host.
  T nested(T)(scope T delegate() @safe action) {
    if (_nativeDepth >= maxNativeDepth) {
      throw raised("RecursionError", "maximum recursion depth exceeded");
    }
    _nativeDepth++;
    scope (exit) _nativeDepth--;
    return action();
  }

  // Input and output

  void print(const(char)[] text) {
    if (_limits.maxOutputBytes - _outputBytes < text.length) {
      _buffer ~= truncateText(text, _limits.maxOutputBytes - _outputBytes);
      _outputBytes = _limits.maxOutputBytes;
      throw new LimitExceededException("The program printed too much");
    }
    _outputBytes += text.length;
    _buffer ~= text;
    if (_buffer.data.length >= outputBufferSize) {
      flush();
    }
  }

  private static const(char)[] truncateText(const(char)[] text, size_t length) {
    while (length > 0 && (text[length] & 0xC0) == 0x80) {
      length--;
    }
    return text[0 .. length];
  }

  void flush() {
    if (_buffer.data.length) {
      _host.write(_buffer.data);
      _buffer.clear();
    }
  }

  bool readLine(out string line) {
    flush();
    return _host.readLine !is null && _host.readLine(line);
  }

  double secondsSinceEpoch() {
    return _host.secondsSinceEpoch is null ? 0 : _host.secondsSinceEpoch();
  }

  /// Stable number of an object for id() and the default text of instances
  size_t identityOf(HeapObject object) {
    if (auto known = object in _identities) {
      return *known;
    }
    allocate(4);
    return _identities[object] = ++_nextIdentity * 16;
  }

  // Calls

  /// Call anything that is callable and wait for its result.
  Value call(Value callee, Value[] arguments, string[] names = null) {
    return nested(() {
      Value result;
      const base = _depth;
      return enter(callee, arguments, names, result) ? execute(base) : result;
    });
  }

  /// Call a method that is written in Python.
  Value callSpecial(Value receiver, Value method, Value[] arguments...) {
    return call(method, receiver ~ arguments);
  }

  /// Function whose class context is needed by super()
  Frame callerFrame() {
    return _frame;
  }

  /**
   * Start a call.
   *
   * Returns: true if a new frame has to be executed, false if the result is available
   */
  private bool enter(Value callee, Value[] arguments, string[] names, out Value result) {
    switch (callee.kind) with (ValueKind) {
      case function_:
        auto target = callee.as!FunctionObject;
        auto frame = createFrame(target.code, target);
        bindArguments(frame, target, arguments, names);
        if (target.code.isGenerator) {
          allocate(8 + frame.slots.length);
          result = Value(new GeneratorObject(this, frame));
          return false;
        }
        push(frame);
        return true;
      case native:
        auto target = callee.as!NativeObject;
        if (target.receiver is null) {
          result = target.implementation(this, Arguments(target.name, Value.init, arguments, names));
          return false;
        }
        if (arguments.length == names.length || !classOf(arguments[0]).isSubclassOf(target.receiver)) {
          throw typeError("method '" ~ target.name ~ "' needs a '" ~ target.receiver.name ~ "' object");
        }
        result = target.implementation(this, Arguments(target.name, arguments[0], arguments[1 .. $], names));
        return false;
      case method:
        auto target = callee.as!MethodObject;
        return enter(target.callee, target.receiver ~ arguments, names, result);
      case class_:
        return instantiate(callee.as!ClassObject, arguments, names, result);
      case staticMethod:
        return enter(callee.as!WrapperObject.callee, arguments, names, result);
      case instance:
        auto special = findSpecial(callee, "__call__");
        if (!special.isUndefined) {
          return enter(special, callee ~ arguments, names, result);
        }
        goto default;
      default:
        throw typeError("'" ~ typeName(callee) ~ "' object is not callable");
    }
  }

  private bool instantiate(ClassObject type, Value[] arguments, string[] names, out Value result) {
    if (type.isBuiltin && !type.constructor.isUndefined) {
      return enter(type.constructor, arguments, names, result);
    }
    const isException = type.isSubclassOf(builtinClass("BaseException"));
    if (type.isBuiltin && !isException) {
      throw typeError("cannot create '" ~ type.name ~ "' instances");
    }
    allocate(8 + arguments.length);
    auto instance = isException ? new ExceptionObject(type, arguments[0 .. $ - names.length].dup) : new InstanceObject(type);
    result = Value(instance);
    auto constructor = type.lookup("__init__");
    if (constructor.kind == ValueKind.native) {
      if (names.length || (arguments.length && !isException)) {
        throw typeError(type.name ~ "() takes no " ~ (isException ? "keyword " : "") ~ "arguments");
      }
      return false;
    }
    Value ignored;
    if (enter(constructor, result ~ arguments, names, ignored)) {
      _frame.result = result;
      return true;
    }
    return false;
  }

  private Frame createFrame(Code code, FunctionObject callee) {
    Frame frame;
    if (_pooled) {
      frame = _pool[--_pooled];
    } else {
      frame = new Frame;
    }
    const size = code.locals.length + 8;
    if (frame.slots.length < size) {
      allocate(size + 8);
      frame.slots.length = size;
    }
    frame.code = code;
    frame.callee = callee;
    frame.top = code.locals.length;
    frame.address = 0;
    if (code.cells.length) {
      allocate(code.ownCells * 2);
      frame.cells = new CellObject[code.cells.length];
      foreach (i; 0 .. code.ownCells) {
        frame.cells[i] = new CellObject;
      }
      if (callee !is null) {
        frame.cells[code.ownCells .. $] = callee.closure;
      }
    }
    return frame;
  }

  private void push(Frame frame) {
    if (_depth >= _limits.maxCallDepth) {
      throw raised("RecursionError", "maximum recursion depth exceeded");
    }
    if (_depth == _frames.length) {
      _frames.length = _depth * 2 + 16;
    }
    _frames[_depth++] = frame;
    _frame = frame;
  }

  private void popFrame() {
    auto frame = _frame;
    _frames[--_depth] = null;
    _frame = _depth ? _frames[_depth - 1] : null;
    if (!frame.code.isGenerator && _pooled < maxPooledFrames && frame.slots.length < 256) {
      frame.slots[] = Value.init;
      frame.cells = null;
      frame._handlerCount = 0;
      frame.namespace = null;
      frame.result = Value.init;
      frame.callee = null;
      _pool[_pooled++] = frame;
    }
  }

  private void bindArguments(Frame frame, FunctionObject callee, Value[] arguments, string[] names) {
    auto code = callee.code;
    const positional = arguments.length - names.length;
    auto locals = frame.slots;
    const direct = positional < code.positionalCount ? positional : code.positionalCount;
    locals[0 .. direct] = arguments[0 .. direct];
    if (positional > code.positionalCount && code.restSlot < 0) {
      throw typeError(callee.name ~ "() takes " ~ code.positionalCount.to!string ~ " positional argument(s) but "
          ~ positional.to!string ~ " were given");
    }
    if (code.restSlot >= 0) {
      locals[code.restSlot] = tuple(arguments[direct .. positional].dup);
    }

    DictionaryObject others;
    if (code.keywordSlot >= 0) {
      others = new DictionaryObject;
      allocate(4);
    }
    foreach (i, name; names) {
      ptrdiff_t slot = -1;
      foreach (candidate; code.positionalOnly .. code.parameterCount) {
        if (code.locals[candidate] == name) {
          slot = candidate;
          break;
        }
      }
      if (slot < 0) {
        if (others is null) {
          throw typeError(callee.name ~ "() got an unexpected keyword argument '" ~ name ~ "'");
        }
        this.setItem(others, text(name), arguments[positional + i]);
      } else if (!locals[slot].isUndefined) {
        throw typeError(callee.name ~ "() got multiple values for argument '" ~ name ~ "'");
      } else {
        locals[slot] = arguments[positional + i];
      }
    }
    if (others !is null) {
      locals[code.keywordSlot] = Value(others);
    }

    foreach (slot; direct .. code.parameterCount) {
      if (locals[slot].isUndefined) {
        if (callee.defaults.length == 0 || callee.defaults[slot].isUndefined) {
          throw typeError(callee.name ~ "() missing required argument: '" ~ code.locals[slot] ~ "'");
        }
        locals[slot] = callee.defaults[slot];
      }
    }
    foreach (captured; code.capturedParameters) {
      frame.cells[captured[1]].value = locals[captured[0]];
    }
  }

  /// Continue a generator. `isFinished` tells a return value from a yielded one.
  private Value resume(Frame frame, RaisedException error, out bool isFinished) {
    const base = _depth;
    auto result = nested(() {
      push(frame);
      if (error !is null && !unwind(base, error)) {
        throw error;
      }
      return execute(base);
    });
    isFinished = frame.address < 0;
    return result;
  }

  // Execution

  /// Run until the frame above `base` has finished.
  private Value execute(size_t base) {
    while (true) {
      try {
        return dispatch(base);
      } catch (RaisedException error) {
        if (!unwind(base, error)) {
          throw error;
        }
      }
    }
  }

  /// Find a handler for the exception. Returns false if there is none above `base`.
  private bool unwind(size_t base, RaisedException error) {
    if (error.value.line == 0) {
      error.value.line = currentLine;
    }
    while (_depth > base) {
      if (_frame._handlerCount) {
        const handler = _frame._handlers[--_frame._handlerCount];
        _frame.top = handler.top;
        _frame.push(Value(error.value));
        _frame.address = handler.address;
        return true;
      }
      popFrame();
    }
    return false;
  }

  private Value dispatch(size_t base) {
    auto frame = _frame;
    while (true) {
      if (++_steps >= _nextCheckpoint) {
        checkpoint();
      }
      const instruction = frame.code.instructions[frame.address++];
      const a = instruction.a;
      const b = instruction.b;
      final switch (instruction.opcode) {
        case Opcode.pushConstant: frame.push(frame.code.constants[a]); break;
        case Opcode.pop: frame.top--; break;
        case Opcode.duplicate: frame.push(frame.peek); break;
        case Opcode.duplicatePair:
          frame.push(frame.peek(1));
          frame.push(frame.peek(1));
          break;
        case Opcode.swap: {
          auto top = frame.peek;
          frame.peek = frame.peek(1);
          frame.peek(1) = top;
          break;
        }
        case Opcode.rotateThree: {
          auto top = frame.peek;
          frame.peek = frame.peek(1);
          frame.peek(1) = frame.peek(2);
          frame.peek(2) = top;
          break;
        }

        case Opcode.loadLocal: {
          auto value = frame.slots[a];
          if (value.isUndefined) {
            throw unbound(frame.code.locals[a]);
          }
          frame.push(value);
          break;
        }
        case Opcode.storeLocal: frame.slots[a] = frame.pop(); break;
        case Opcode.deleteLocal:
          if (frame.slots[a].isUndefined) {
            throw unbound(frame.code.locals[a]);
          }
          frame.slots[a] = Value.init;
          break;
        case Opcode.loadCell: {
          auto value = frame.cells[a].value;
          if (value.isUndefined) {
            throw unbound(frame.code.cells[a]);
          }
          frame.push(value);
          break;
        }
        case Opcode.storeCell: frame.cells[a].value = frame.pop(); break;
        case Opcode.deleteCell:
          if (frame.cells[a].value.isUndefined) {
            throw unbound(frame.code.cells[a]);
          }
          frame.cells[a].value = Value.init;
          break;
        case Opcode.loadGlobal: {
          auto value = _globals[a];
          if (value.isUndefined) {
            value = _builtins[a];
            if (value.isUndefined) {
              throw undefinedName(_program.globals[a]);
            }
          }
          frame.push(value);
          break;
        }
        case Opcode.storeGlobal: _globals[a] = frame.pop(); break;
        case Opcode.deleteGlobal:
          if (_globals[a].isUndefined) {
            throw undefinedName(_program.globals[a]);
          }
          _globals[a] = Value.init;
          break;
        case Opcode.loadNamespace:
          if (auto value = frame.code.names[a] in frame.namespace.attributes) {
            frame.push(*value);
            frame.address = b;
          }
          break;
        case Opcode.storeNamespace:
          allocate(4);
          frame.namespace.attributes[frame.code.names[a]] = frame.pop();
          break;
        case Opcode.deleteNamespace:
          if (!frame.namespace.attributes.remove(frame.code.names[a])) {
            throw undefinedName(frame.code.names[a]);
          }
          break;

        case Opcode.loadAttribute: {
          auto value = this.findAttribute(frame.peek, frame.code.names[a]);
          if (value.isUndefined) {
            if (b) {
              throw raised("ImportError", "cannot import name '" ~ frame.code.names[a] ~ "' from '"
                  ~ frame.peek.as!ModuleObject.name ~ "'");
            }
            throw missingAttribute(frame.peek, frame.code.names[a]);
          }
          frame.peek = value;
          break;
        }
        case Opcode.storeAttribute: {
          auto object = frame.pop();
          this.setAttribute(object, frame.code.names[a], frame.pop());
          break;
        }
        case Opcode.deleteAttribute: this.deleteAttribute(frame.pop(), frame.code.names[a]); break;
        case Opcode.loadIndex: {
          auto index = frame.pop();
          frame.peek = this.getItem(frame.peek, index);
          break;
        }
        case Opcode.storeIndex: {
          auto index = frame.pop();
          auto object = frame.pop();
          this.setItem(object, index, frame.pop());
          break;
        }
        case Opcode.deleteIndex: {
          auto index = frame.pop();
          this.deleteItem(frame.pop(), index);
          break;
        }
        case Opcode.buildSlice: {
          auto step = frame.pop();
          auto stop = frame.pop();
          frame.peek = Value(new SliceObject(frame.peek, stop, step));
          break;
        }

        case Opcode.binary: {
          auto right = frame.pop();
          frame.peek = binary(cast(BinaryOperator) a, frame.peek, right, b != 0);
          break;
        }
        case Opcode.unary: frame.peek = this.applyUnary(cast(UnaryOperator) a, frame.peek); break;
        case Opcode.compare: {
          auto right = frame.pop();
          frame.peek = compareValues(cast(Comparison) a, frame.peek, right);
          break;
        }
        case Opcode.jump: frame.address = a; break;
        case Opcode.jumpIfFalse:
          if (!isTrue(frame.pop())) {
            frame.address = a;
          }
          break;
        case Opcode.jumpIfTrue:
          if (isTrue(frame.pop())) {
            frame.address = a;
          }
          break;
        case Opcode.jumpIfFalseOrPop:
          if (isTrue(frame.peek)) {
            frame.top--;
          } else {
            frame.address = a;
          }
          break;
        case Opcode.jumpIfTrueOrPop:
          if (isTrue(frame.peek)) {
            frame.address = a;
          } else {
            frame.top--;
          }
          break;
        case Opcode.jumpUnless: {
          auto right = frame.pop();
          auto left = frame.pop();
          if (!isTrue(compareValues(cast(Comparison) b, left, right))) {
            frame.address = a;
          }
          break;
        }

        case Opcode.buildList: {
          auto items = frame.slots[frame.top - a .. frame.top].dup;
          frame.top -= a;
          frame.push(list(items));
          break;
        }
        case Opcode.buildTuple: {
          auto items = frame.slots[frame.top - a .. frame.top].dup;
          frame.top -= a;
          frame.push(tuple(items));
          break;
        }
        case Opcode.buildSet: {
          auto set = new SetObject;
          allocate(4);
          foreach (item; frame.slots[frame.top - a .. frame.top]) {
            this.addItem(set, item);
          }
          frame.top -= a;
          frame.push(Value(set));
          break;
        }
        case Opcode.buildDictionary: {
          auto dictionary = new DictionaryObject;
          allocate(4);
          auto items = frame.slots[frame.top - a * 2 .. frame.top];
          foreach (i; 0 .. a) {
            this.setItem(dictionary, items[i * 2], items[i * 2 + 1]);
          }
          frame.top -= a * 2;
          frame.push(Value(dictionary));
          break;
        }
        case Opcode.listAppend: {
          auto item = frame.pop();
          allocate(1);
          frame.peek(a).as!ListObject.items ~= item;
          break;
        }
        case Opcode.setAdd: {
          auto item = frame.pop();
          this.addItem(frame.peek(a).as!SetObject, item);
          break;
        }
        case Opcode.dictionarySet: {
          auto value = frame.pop();
          auto key = frame.pop();
          this.setItem(frame.peek(a).as!DictionaryObject, key, value);
          break;
        }
        case Opcode.listExtend: {
          auto items = this.collect(frame.pop());
          frame.peek.as!ListObject.items ~= items;
          break;
        }
        case Opcode.setUpdate: {
          auto items = frame.pop();
          auto set = frame.peek.as!SetObject;
          this.each(items, (Value item) { this.addItem(set, item); return true; });
          break;
        }
        case Opcode.dictionaryUpdate: {
          auto other = frame.pop();
          updateDictionary(frame.peek.as!DictionaryObject, other, a != 0);
          break;
        }
        case Opcode.listToTuple: frame.peek = tuple(frame.peek.as!ListObject.items); break;
        case Opcode.unpack: unpack(frame, a); break;
        case Opcode.unpackStar: unpackStar(frame, a, b); break;
        case Opcode.formatValue: {
          auto format = b ? frame.pop().as!TextObject.text : "";
          auto value = frame.peek;
          if (a) {
            value = text(a == 's' ? this.toText(value) : a == 'r' ? this.represent(value) : escapeNonAscii(this.represent(value)));
          }
          frame.peek = text(this.formatValue(value, format));
          break;
        }
        case Opcode.buildText: {
          Appender!string result;
          foreach (part; frame.slots[frame.top - a .. frame.top]) {
            result ~= part.as!TextObject.text;
            checkTextSize(result.data.length);
          }
          frame.top -= a;
          frame.push(text(result.data));
          break;
        }

        case Opcode.makeFunction: makeFunction(frame, frame.code.children[a]); break;
        case Opcode.makeClass:
          beginClass(frame, frame.code.children[a]);
          frame = _frame;
          break;
        case Opcode.call: {
          const start = frame.top - a;
          auto callee = frame.slots[start - 1];
          Value result;
          const isEntered = enter(callee, frame.slots[start .. frame.top], b >= 0 ? frame.code.keywords[b] : null, result);
          frame.top = start - 1;
          if (isEntered) {
            frame = _frame;
          } else {
            frame.push(result);
          }
          break;
        }
        case Opcode.loadMethod: {
          Value receiver;
          auto callee = this.findMethod(frame.peek, frame.code.names[a], receiver);
          if (callee.isUndefined) {
            throw missingAttribute(frame.peek, frame.code.names[a]);
          }
          frame.peek = callee;
          frame.push(receiver);
          break;
        }
        case Opcode.callMethod: {
          const start = frame.top - a;
          auto callee = frame.slots[start - 2];
          const first = frame.slots[start - 1].isUndefined ? start : start - 1;
          Value result;
          const isEntered = enter(callee, frame.slots[first .. frame.top], b >= 0 ? frame.code.keywords[b] : null, result);
          frame.top = start - 2;
          if (isEntered) {
            frame = _frame;
          } else {
            frame.push(result);
          }
          break;
        }
        case Opcode.callSpread: {
          auto keywords = frame.pop().as!DictionaryObject;
          auto arguments = frame.pop().as!ListObject.items;
          auto callee = frame.pop();
          string[] names;
          foreach (entry; keywords.table.entries) {
            names ~= entry.key.as!TextObject.text;
            arguments ~= entry.value;
          }
          charge(arguments.length / 8);
          Value result;
          if (enter(callee, arguments, names, result)) {
            frame = _frame;
          } else {
            frame.push(result);
          }
          break;
        }
        case Opcode.return_: {
          auto value = frame.pop();
          if (!frame.result.isUndefined) {
            if (!value.isNone) {
              throw typeError("__init__() should return None, not '" ~ typeName(value) ~ "'");
            }
            value = frame.result;
          }
          if (frame.code.isGenerator) {
            frame.address = -1;
          }
          popFrame();
          if (_depth == base) {
            return value;
          }
          frame = _frame;
          frame.push(value);
          break;
        }
        case Opcode.yield_: {
          auto value = frame.pop();
          popFrame();
          return value;
        }

        case Opcode.getIterator: frame.peek = Value(this.iterate(frame.peek)); break;
        case Opcode.forNext: {
          Value value;
          if (frame.peek.as!IteratorObject.next(value)) {
            frame.push(value);
          } else {
            frame.top--;
            frame.address = a;
          }
          break;
        }
        case Opcode.iteratorResult: frame.peek = frame.peek.as!IteratorObject.result; break;

        case Opcode.raise: raise(frame, a); break;
        case Opcode.reraise: throw new RaisedException(frame.pop().as!ExceptionObject);
        case Opcode.raiseAssertion:
          throw new RaisedException(new ExceptionObject(builtinClass("AssertionError"), a ? [frame.pop()] : null));
        case Opcode.matchException: {
          auto type = frame.pop();
          frame.peek = Value(matchesException(frame.peek.as!ExceptionObject, type));
          break;
        }
        case Opcode.setupTry:
          if (frame._handlerCount == frame._handlers.length) {
            frame._handlers.length = frame._handlerCount + 4;
          }
          frame._handlers[frame._handlerCount++] = Frame.Handler(a, frame.top);
          break;
        case Opcode.endTry: frame._handlerCount--; break;
        case Opcode.pushAddress: frame.push(Value(long(a))); break;
        case Opcode.endFinally: {
          auto marker = frame.pop();
          if (marker.kind == ValueKind.instance) {
            throw new RaisedException(marker.as!ExceptionObject);
          }
          frame.address = cast(int) marker.integer;
          break;
        }
        case Opcode.withEnter: {
          auto manager = frame.peek;
          auto enterMethod = findSpecial(manager, "__enter__");
          if (enterMethod.isUndefined || findSpecial(manager, "__exit__").isUndefined) {
            throw typeError("'" ~ typeName(manager) ~ "' object does not support the context manager protocol");
          }
          frame.slots[a] = manager;
          frame.peek = callSpecial(manager, enterMethod);
          break;
        }
        case Opcode.withExit: {
          auto manager = frame.slots[a];
          auto exitMethod = findSpecial(manager, "__exit__");
          auto marker = frame.peek;
          if (marker.kind != ValueKind.instance) {
            callSpecial(manager, exitMethod, Value.none, Value.none, Value.none);
          } else if (isTrue(callSpecial(manager, exitMethod, Value(marker.as!ExceptionObject.type), marker, Value.none))) {
            frame.peek = Value(long(b));
          }
          break;
        }
        case Opcode.importModule: {
          const name = frame.code.names[a];
          if (name !in _modules) {
            _modules[name] = createModule(name);
          }
          frame.push(_modules[name]);
          break;
        }
      }
    }
  }

  // The most frequent operand types are handled here, everything else by the operators module

  private Value binary(BinaryOperator operator, Value left, Value right, bool inPlace) {
    import core.checkedint : adds, muls, subs;

    if (left.kind == ValueKind.integer && right.kind == ValueKind.integer) {
      bool overflow;
      long result;
      switch (operator) {
        case BinaryOperator.add: result = adds(left.integer, right.integer, overflow); break;
        case BinaryOperator.subtract: result = subs(left.integer, right.integer, overflow); break;
        case BinaryOperator.multiply: result = muls(left.integer, right.integer, overflow); break;
        default: overflow = true;
      }
      if (!overflow) {
        return Value(result);
      }
    } else if (left.kind == ValueKind.floating && right.kind == ValueKind.floating) {
      switch (operator) {
        case BinaryOperator.add: return Value(left.floating + right.floating);
        case BinaryOperator.subtract: return Value(left.floating - right.floating);
        case BinaryOperator.multiply: return Value(left.floating * right.floating);
        default:
      }
    }
    return this.applyBinary(operator, left, right, inPlace);
  }

  private Value compareValues(Comparison operator, Value left, Value right) {
    if (left.kind == ValueKind.integer && right.kind == ValueKind.integer) {
      switch (operator) {
        case Comparison.equal: return Value(left.integer == right.integer);
        case Comparison.notEqual: return Value(left.integer != right.integer);
        case Comparison.less: return Value(left.integer < right.integer);
        case Comparison.lessEqual: return Value(left.integer <= right.integer);
        case Comparison.greater: return Value(left.integer > right.integer);
        case Comparison.greaterEqual: return Value(left.integer >= right.integer);
        default:
      }
    }
    return this.applyComparison(operator, left, right);
  }

  private bool isTrue(Value value) {
    return value.kind == ValueKind.boolean ? value.integer != 0 : this.truthOf(value);
  }

  // Details of single instructions

  private static RaisedException unbound(string name) {
    return raised("UnboundLocalError", "cannot access local variable '" ~ name ~ "' where it is not associated with a value");
  }

  private static RaisedException undefinedName(string name) {
    return raised("NameError", "name '" ~ name ~ "' is not defined");
  }

  private void unpack(Frame frame, int count) {
    auto source = frame.pop();
    Value[] items;
    if (source.kind == ValueKind.tuple || source.kind == ValueKind.list) {
      items = source.as!SequenceObject.items;
    } else {
      this.each(source, (Value item) {
        items ~= item;
        return items.length <= count;
      });
    }
    if (items.length != count) {
      throw valueError(items.length > count ? "too many values to unpack (expected " ~ count.to!string ~ ")"
          : "not enough values to unpack (expected " ~ count.to!string ~ ", got " ~ items.length.to!string ~ ")");
    }
    foreach_reverse (item; items) {
      frame.push(item);
    }
  }

  private void unpackStar(Frame frame, int before, int after) {
    auto items = this.collect(frame.pop());
    if (items.length < before + after) {
      throw valueError("not enough values to unpack (expected at least " ~ (before + after).to!string ~ ", got "
          ~ items.length.to!string ~ ")");
    }
    const end = items.length - after;
    foreach_reverse (item; items[end .. $]) {
      frame.push(item);
    }
    frame.push(list(items[before .. end].dup));
    foreach_reverse (item; items[0 .. before]) {
      frame.push(item);
    }
  }

  private void updateDictionary(DictionaryObject target, Value source, bool isCall) {
    if (source.kind != ValueKind.dictionary) {
      throw typeError("'" ~ typeName(source) ~ "' object is not a mapping");
    }
    foreach (entry; source.as!DictionaryObject.table.entries) {
      if (entry.key.isUndefined) {
        continue;
      }
      if (isCall) {
        if (!entry.key.isText) {
          throw typeError("keywords must be strings");
        }
        if (this.contains(target, entry.key)) {
          throw typeError("got multiple values for keyword argument '" ~ entry.key.as!TextObject.text ~ "'");
        }
      }
      this.setItem(target, entry.key, entry.value);
      charge(1);
    }
  }

  private void makeFunction(Frame frame, Code code) {
    auto result = new FunctionObject;
    allocate(8 + code.parameterCount);
    result.code = code;
    result.name = code.name;
    // Methods and the functions inside of them know their class, which super() needs
    result.owner = frame.namespace !is null ? frame.namespace : frame.callee !is null ? frame.callee.owner : null;
    if (code.defaultParameters.length) {
      result.defaults.length = code.parameterCount;
      foreach_reverse (slot; code.defaultParameters) {
        result.defaults[slot] = frame.pop();
      }
    }
    foreach (cell; code.closure) {
      result.closure ~= frame.cells[cell];
    }
    frame.push(Value(result));
  }

  private void beginClass(Frame frame, Code code) {
    auto bases = frame.pop().as!TupleObject.items;
    auto type = this.createClass(code.name, bases);
    allocate(12 + type.order.length);
    auto inner = createFrame(code, null);
    foreach (i, cell; code.closure) {
      inner.cells[code.ownCells + i] = frame.cells[cell];
    }
    inner.namespace = type;
    inner.result = Value(type);
    push(inner);
  }

  private void raise(Frame frame, int count) {
    if (count == 0) {
      throw runtimeError("No active exception to reraise");
    }
    auto cause = count == 2 ? frame.pop() : Value.none;
    auto exception = toException(frame.pop());
    if (count == 2) {
      exception.cause = cause.isNone ? cause : Value(toException(cause));
    }
    // Raising a stored exception again reports the new place
    exception.line = 0;
    throw new RaisedException(exception);
  }

  /// Exception classes are raised by creating an instance of them.
  ExceptionObject toException(Value value) {
    if (value.kind == ValueKind.class_ && value.as!ClassObject.isSubclassOf(builtinClass("BaseException"))) {
      value = call(value, null);
    }
    auto exception = value.kind == ValueKind.instance ? cast(ExceptionObject) value.object : null;
    if (exception is null) {
      throw typeError("exceptions must derive from BaseException");
    }
    return exception;
  }

  private bool matchesException(ExceptionObject exception, Value type) {
    if (type.kind == ValueKind.tuple) {
      foreach (item; type.as!TupleObject.items) {
        if (matchesException(exception, item)) {
          return true;
        }
      }
      return false;
    }
    if (type.kind != ValueKind.class_ || !type.as!ClassObject.isSubclassOf(builtinClass("BaseException"))) {
      throw typeError("catching classes that do not inherit from BaseException is not allowed");
    }
    return exception.type.isSubclassOf(type.as!ClassObject);
  }
}
