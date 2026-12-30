module uim.compilers.java.domain.services.virtualmachine;

import std.array : Appender;
import std.conv : to;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.exceptions;
import arithmetic = uim.compilers.java.domain.services.arithmetic;
import uim.compilers.java.domain.services.arithmetic;
import uim.compilers.java.domain.services.dconversion : DInstance;
import uim.compilers.java.domain.services.dlibrary;
import uim.compilers.java.domain.services.natives;
import uim.compilers.java.domain.services.texts;
import uim.compilers.java.domain.types;

@safe:

/// Connects a running program to its surroundings.
struct MachineHost {
  void delegate(const(char)[] text) @safe write;
  bool delegate(out string line) @safe readLine; /// Returns false at the end of the input
  double delegate() @safe secondsSinceEpoch;
  void delegate() @safe checkpoint; /// Called regularly, may throw to abort the program
  DLibrary library;                 /// The same one that compiled the program, or null
}

/// Carries a Java exception from native code to the handlers of the program.
final class RaisedException : Exception {
  HeapObject value;

  this(HeapObject value) pure nothrow {
    super("Java exception");
    this.value = value;
  }
}

/// The program has called System.exit().
final class ExitException : Exception {
  this() pure nothrow {
    super("Exit");
  }
}

/// Executes bytecode inside of a sandbox. Every run needs a new instance.
final class VirtualMachine {
  private enum checkpointInterval = 65_536;
  private enum outputBufferSize = 8192;
  private enum cacheSize = 1024;

  // Fields of java.lang.Throwable
  private enum messageField = 0;
  private enum lineField = 2;

  private struct Frame {
    Code code;
    int address;
    size_t base;
    size_t top;
  }

  private struct CacheEntry {
    int type = -1;
    int selector;
    int method;
  }

  private Bytecode _program;
  private ExecutionLimits _limits;
  private MachineHost _host;
  private DCall[size_t] _calls; /// Methods that are written in D
  private size_t _currentNative;
  private Native[] _natives;   /// For every method, null without native implementation

  private Value[] _stack;      /// Locals and operands of all frames
  private Frame[] _frames;
  private size_t _depth;
  private Value[] _statics;
  private bool[] _initialized; /// Classes whose initializer was started or is not needed
  private TextObject[] _texts;
  private BoxObject[256][TypeKind.double_ + 1] _boxes;
  private ClassObject[] _classObjects;
  private CacheEntry[cacheSize] _cache;

  private ulong _steps;
  private ulong _nextCheckpoint;
  private size_t _allocated;   /// Cells since the last memory check, plus the ones alive at that time
  private uint _mark;
  private size_t _outputBytes;
  private Appender!(char[]) _buffer;
  private int _nextIdentity = 0x1b6d3586;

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
   * Throws: JavaRuntimeException with the source line, or
   *         LimitExceededException when the sandbox stops the program.
   */
  ExecutionStatus run() {
    scope (exit) flush();
    try {
      _statics.length = _program.staticCount;
      _texts.length = _program.texts.length;
      _classObjects.length = _program.classes.length;
      _initialized.length = _program.classes.length;
      foreach (i, type; _program.classes) {
        _initialized[i] = type.initializer < 0 && (type.superclass < 0 || type.isInterface || _initialized[type.superclass]);
      }
      foreach (code; _program.methods) {
        auto native = code.native.length ? findNative(code.native) : null;
        if (native is null && code.native.length) {
          _calls[_natives.length] = findCall(code.native);
          native = &callForeign;
        }
        _natives ~= native;
      }
      _stack.length = 1024;
      scheduleCheckpoint();
      _stack[0] = newArray(textArrayClass(), 0);
      auto main = _program.methods[_program.main];
      enter(main, 0);
      startInitializer(main.classIndex, main.localCount + main.stackSize);
      execute();
      return ExecutionStatus.completed;
    } catch (ExitException) {
      return ExecutionStatus.stopped;
    } catch (RaisedException error) {
      const line = cast(uint) error.value.slots[lineField].integer;
      throw new JavaRuntimeException(describe(error.value), line);
    } catch (JavaRuntimeException error) {
      if (error.sourceLine == 0) {
        error.sourceLine = currentLine;
      }
      throw error;
    }
  }

  private DCall findCall(string name) {
    if (_host.library is null) {
      throw new ValidationException("The program needs a D library: " ~ name);
    }
    return _host.library.findCall(name);
  }

  private static Value callForeign(VirtualMachine machine, Value[] arguments) {
    return machine._calls[machine._currentNative](machine, arguments);
  }

  /// The class String[].
  RuntimeClass textArrayClass() {
    if (_textArrayClass is null) {
      const text = _program.classNumbers["String"];
      foreach (type; _program.classes) {
        if (type.elementKind == TypeKind.class_ && type.element == text) {
          _textArrayClass = type;
        }
      }
    }
    return _textArrayClass;
  }

  /// The class char[].
  RuntimeClass characterArrayClass() {
    if (_characterArrayClass is null) {
      foreach (type; _program.classes) {
        if (type.elementKind == TypeKind.char_) {
          _characterArrayClass = type;
        }
      }
    }
    return _characterArrayClass;
  }

  private RuntimeClass _textArrayClass, _characterArrayClass;

  /// Text of an uncaught exception, created by the program itself.
  private string describe(HeapObject error) {
    const name = error.type.qualifiedName;
    try {
      _depth = 0;
      _stack[0] = Value.of(error);
      auto target = _program.methods[implementationOf(error.type, _program.describe)];
      enter(target, 0);
      auto result = cast(TextObject) execute().object;
      return result is null ? name : result.text.toUtf8;
    } catch (RaisedException) {
      return name;
    } catch (ExitException) {
      return name;
    }
  }

  /// Source line of the innermost call in the program itself.
  private uint currentLine() const {
    foreach_reverse (ref frame; _frames[0 .. _depth]) {
      if (!frame.code.isLibrary && frame.address > 0) {
        return frame.code.lines[frame.address - 1];
      }
    }
    return 0;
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
    size_t total = _stack.length;
    HeapObject[] pending;
    size_t count;
    void visit(const ref Value value) @safe {
      auto object = (() @trusted => cast(HeapObject) value.object)();
      if (object !is null && object.mark != _mark) {
        object.mark = _mark;
        total += object.cells;
        if (object.slots.length) {
          if (count == pending.length) {
            pending.length = count * 2 + 256;
          }
          pending[count++] = object;
        }
      }
    }
    foreach (ref value; _statics) {
      visit(value);
    }
    if (_depth) {
      const frame = _frames[_depth - 1];
      foreach (ref value; _stack[0 .. frame.base + frame.code.localCount + frame.code.stackSize]) {
        visit(value);
      }
    }
    while (count) {
      auto object = pending[--count];
      if (object.type.isArray && object.type.elementKind < TypeKind.class_) {
        continue;
      }
      foreach (ref value; object.slots) {
        visit(value);
      }
    }
    charge(total / 8);
    return total;
  }

  /// Bytecode can be shared by machines, so every measurement needs its own mark.
  private static uint nextMark() {
    static uint counter;
    return ++counter;
  }

  // Values

  RuntimeClass classNamed(string name) {
    return _program.classes[_program.classNumbers[name]];
  }

  RuntimeClass classNumber(int number) {
    return _program.classes[number];
  }

  /// New String object within the limits of the sandbox.
  Value text(wstring content) {
    if (content.length > _limits.maxTextLength) {
      throw new LimitExceededException("The string is too long");
    }
    allocate(5 + content.length / 8);
    return Value.of(new TextObject(_stringClass is null ? _stringClass = classNamed("String") : _stringClass, content));
  }

  private RuntimeClass _stringClass;

  /// The only object for equal texts, which text constants use as well.
  Value intern(wstring content) {
    charge(100 + content.length / 4);
    if (_interned is null) {
      foreach (i, constant; _program.texts) {
        if (_texts[i] is null) {
          _texts[i] = cast(TextObject) text(constant).object;
        }
        _interned[constant] = _texts[i];
      }
    }
    if (auto known = content in _interned) {
      return Value.of(*known);
    }
    allocate(4);
    auto result = cast(TextObject) text(content).object;
    _interned[content] = result;
    return Value.of(result);
  }

  private TextObject[wstring] _interned;

  void checkTextLength(size_t length) {
    if (length > _limits.maxTextLength) {
      throw new LimitExceededException("The string is too long");
    }
  }

  size_t maxTextLength() const {
    return _limits.maxTextLength;
  }

  Value newArray(RuntimeClass type, long size) {
    if (size < 0) {
      throw raised("NegativeArraySizeException", size.to!string);
    }
    allocate(3 + cast(size_t) size);
    charge(size / 2);
    return Value.of(new HeapObject(type, cast(size_t) size));
  }

  private Value newArray(RuntimeClass type, const Value[] sizes) {
    // Java checks all sizes before it creates anything
    foreach (size; sizes) {
      if (size.integer < 0) {
        throw raised("NegativeArraySizeException", size.integer.to!string);
      }
    }
    // The parts are not reachable yet while they are created, so check the total in advance
    double cells = 0;
    double count = 1;
    foreach (size; sizes) {
      cells += count * (3 + size.integer);
      count *= size.integer;
    }
    if (cells > _limits.maxCells) {
      throw new LimitExceededException("The program uses too much memory");
    }
    return newNestedArray(type, sizes);
  }

  private Value newNestedArray(RuntimeClass type, const Value[] sizes) {
    auto result = newArray(type, sizes[0].integer);
    if (sizes.length > 1) {
      auto element = _program.classes[type.element];
      foreach (ref slot; result.object.slots) {
        slot = newNestedArray(element, sizes[1 .. $]);
      }
    }
    return result;
  }

  /// Small numbers always give the same object, like in Java.
  Value box(TypeKind kind, Value value) {
    long index = -1;
    if (kind <= TypeKind.long_) {
      index = kind == TypeKind.char_ || kind == TypeKind.boolean ? value.integer : value.integer + 128;
      if (index >= 0 && index < (kind == TypeKind.char_ ? 128 : 256)) {
        if (auto known = _boxes[kind][cast(size_t) index]) {
          return Value.of(known);
        }
      } else {
        index = -1;
      }
    }
    allocate(4);
    auto result = new BoxObject(boxClass(kind), value);
    if (index >= 0) {
      _boxes[kind][cast(size_t) index] = result;
    }
    return Value.of(result);
  }

  private RuntimeClass[TypeKind.double_ + 1] _boxClasses;

  private RuntimeClass boxClass(TypeKind kind) {
    import uim.compilers.java.domain.services.typesystem : TypeSystem;

    if (_boxClasses[kind] is null) {
      _boxClasses[kind] = classNamed(TypeSystem.boxName(kind));
    }
    return _boxClasses[kind];
  }

  Value classObject(RuntimeClass type) {
    if (_classObjects[type.index] is null) {
      allocate(4);
      _classObjects[type.index] = new ClassObject(classNamed("Class"), type);
    }
    return Value.of(_classObjects[type.index]);
  }

  int identityOf(HeapObject object) {
    if (object.identity == 0) {
      // A simple sequence of different numbers without an obvious order
      _nextIdentity = (_nextIdentity * 1_103_515_245 + 12_345) & int.max;
      object.identity = _nextIdentity ? _nextIdentity : 1;
    }
    return object.identity;
  }

  /// Exception of a library class.
  RaisedException raised(string className, string message = null) {
    auto error = newThrowable(classNamed(className));
    if (message !is null) {
      error.slots[messageField] = text(message.to!wstring);
    }
    return new RaisedException(error);
  }

  private HeapObject newThrowable(RuntimeClass type) {
    allocate(3 + type.fieldCount);
    auto result = new HeapObject(type, type.fieldCount);
    result.slots[lineField].integer = currentLine;
    return result;
  }

  bool isInstance(HeapObject object, RuntimeClass type) const {
    return isSubclass(object.type, type);
  }

  bool isSubclass(const RuntimeClass type, const RuntimeClass target) const {
    if (type is target) {
      return true;
    }
    if (type.isArray && target.isArray) {
      return type.element >= 0 && target.element >= 0
        && isSubclass(_program.classes[type.element], _program.classes[target.element]);
    }
    return type.isSubclassOf(target.index);
  }

  private RaisedException castFailed(HeapObject object, RuntimeClass type) {
    return raised("ClassCastException", "class " ~ object.type.qualifiedName ~ " cannot be cast to class " ~ type.qualifiedName);
  }

  private RaisedException isNull(string action) {
    return raised("NullPointerException", "Cannot " ~ action ~ " because the value is null");
  }

  /// Check an index of an array.
  private RaisedException outOfBounds(long index, size_t length) {
    return raised("ArrayIndexOutOfBoundsException", "Index " ~ index.to!string ~ " out of bounds for length " ~ length.to!string);
  }

  // Input and output

  void print(const(wchar)[] text) {
    const content = text.toUtf8;
    charge(content.length / 16);
    const available = _limits.maxOutputBytes - _outputBytes;
    if (available < content.length) {
      size_t length = available;
      while (length > 0 && (content[length] & 0xC0) == 0x80) {
        length--;
      }
      _buffer ~= content[0 .. length];
      _outputBytes = _limits.maxOutputBytes;
      throw new LimitExceededException("The program printed too much");
    }
    _outputBytes += content.length;
    _buffer ~= content;
    if (_buffer.data.length >= outputBufferSize) {
      flush();
    }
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

  // Calls

  /// Add a frame whose arguments are already on the stack at `base`.
  private void enter(Code code, size_t base) {
    if (_depth >= _limits.maxCallDepth) {
      throw raised("StackOverflowError");
    }
    const end = base + code.localCount + code.stackSize;
    if (end > _stack.length) {
      const size = end * 2;
      allocate(size - _stack.length);
      _stack.length = size;
    }
    _stack[base + code.parameterCount .. base + code.localCount] = Value.init;
    if (_depth == _frames.length) {
      _frames.length = _depth * 2 + 64;
    }
    _frames[_depth++] = Frame(code, 0, base, code.localCount);
  }

  /// Start the initializers of a class and its base classes. Returns true if there are any.
  private bool startInitializer(int number, size_t top) {
    bool isStarted;
    while (number >= 0 && !_initialized[number]) {
      _initialized[number] = true;
      const type = _program.classes[number];
      if (type.initializer >= 0) {
        // The base class comes later and therefore runs first
        enter(_program.methods[type.initializer], top);
        top += _frames[_depth - 1].code.localCount + _frames[_depth - 1].code.stackSize;
        isStarted = true;
      }
      number = type.isInterface ? -1 : type.superclass;
    }
    return isStarted;
  }

  private int implementationOf(RuntimeClass type, int selector) {
    auto entry = &_cache[(type.index * 67 + selector) & (cacheSize - 1)];
    if (entry.type != type.index || entry.selector != selector) {
      auto method = selector in type.implementations;
      if (method is null) {
        throw new JavaRuntimeException("java.lang.AbstractMethodError: " ~ _program.selectors[selector]);
      }
      *entry = CacheEntry(type.index, selector, *method);
    }
    return entry.method;
  }

  /// Find a handler for an exception. Returns false if the program has none.
  private bool unwind(HeapObject error) {
    while (_depth) {
      auto frame = &_frames[_depth - 1];
      const address = frame.address - 1;
      foreach (ref handler; frame.code.handlers) {
        if (address >= handler.start && address < handler.end
            && (handler.type < 0 || isInstance(error, _program.classes[handler.type]))) {
          frame.top = frame.code.localCount + handler.depth;
          _stack[frame.base + frame.top++] = Value.of(error);
          frame.address = handler.address;
          return true;
        }
      }
      _depth--;
    }
    return false;
  }

  /// Run until the last frame has finished. Returns its result.
  private Value execute() {
    while (true) {
      try {
        return dispatch();
      } catch (RaisedException error) {
        if (!unwind(error.value)) {
          throw error;
        }
      }
    }
  }

  private Value dispatch() {
    // Copies of the current frame, which is much faster than using it directly
    Code code;
    const(Instruction)[] instructions;
    Value[] slots;
    int address;
    size_t top;

    void load() {
      const frame = &_frames[_depth - 1];
      code = _frames[_depth - 1].code;
      instructions = code.instructions;
      slots = _stack[frame.base .. frame.base + code.localCount + code.stackSize];
      address = frame.address;
      top = frame.top;
    }

    load();
    scope (failure) {
      // Handlers and messages need the position of the error
      if (_depth && _frames[_depth - 1].code is code) {
        _frames[_depth - 1].address = address;
      }
    }

    while (true) {
      if (++_steps >= _nextCheckpoint) {
        _frames[_depth - 1].address = address + 1;
        checkpoint();
      }
      const instruction = instructions[address++];
      const a = instruction.a;
      final switch (instruction.opcode) {
        case Opcode.pushConstant: slots[top++] = code.constants[a]; break;
        case Opcode.pushInteger: slots[top++] = Value.of(cast(long) a); break;
        case Opcode.pushText:
          if (_texts[a] is null) {
            _texts[a] = cast(TextObject) text(_program.texts[a]).object;
          }
          slots[top++] = Value.of(_texts[a]);
          break;
        case Opcode.pop: top--; break;
        case Opcode.duplicate: slots[top] = slots[top - 1]; top++; break;
        case Opcode.duplicatePair:
          slots[top] = slots[top - 2];
          slots[top + 1] = slots[top - 1];
          top += 2;
          break;
        case Opcode.duplicateBelow:
          slots[top] = slots[top - 1];
          slots[top - 1] = slots[top - 2];
          slots[top - 2] = slots[top];
          top++;
          break;
        case Opcode.duplicateBelowTwo:
          slots[top] = slots[top - 1];
          slots[top - 1] = slots[top - 2];
          slots[top - 2] = slots[top - 3];
          slots[top - 3] = slots[top];
          top++;
          break;
        case Opcode.swap: {
          auto value = slots[top - 1];
          slots[top - 1] = slots[top - 2];
          slots[top - 2] = value;
          break;
        }

        case Opcode.loadLocal: slots[top++] = slots[a]; break;
        case Opcode.storeLocal: slots[a] = slots[--top]; break;
        case Opcode.incrementLocal: slots[a].integer = cast(int)(slots[a].integer + instruction.b); break;
        case Opcode.loadField: {
          auto object = slots[top - 1].object;
          if (object is null) {
            throw failed(address, "read a field");
          }
          slots[top - 1] = object.slots[a];
          break;
        }
        case Opcode.storeField: {
          top -= 2;
          auto object = slots[top].object;
          if (object is null) {
            throw failed(address, "assign a field");
          }
          object.slots[a] = slots[top + 1];
          break;
        }
        case Opcode.loadStatic, Opcode.storeStatic:
          if (!_initialized[instruction.b]) {
            save(address - 1, top);
            if (startInitializer(instruction.b, _frames[_depth - 1].base + slots.length)) {
              load();
              break;
            }
          }
          if (instruction.opcode == Opcode.loadStatic) {
            slots[top++] = _statics[a];
          } else {
            _statics[a] = slots[--top];
          }
          break;

        case Opcode.newArray:
          save(address, top);
          top -= instruction.b;
          slots[top] = newArray(_program.classes[a], slots[top .. top + instruction.b]);
          top++;
          break;
        case Opcode.buildArray: {
          save(address, top);
          auto array = newArray(_program.classes[a], instruction.b);
          top -= instruction.b;
          array.object.slots[] = slots[top .. top + instruction.b];
          slots[top++] = array;
          break;
        }
        case Opcode.arrayLength: {
          auto array = slots[top - 1].object;
          if (array is null) {
            throw failed(address, "read the array length");
          }
          slots[top - 1] = Value.of(cast(long) array.slots.length);
          break;
        }
        case Opcode.cloneArray: {
          auto array = slots[top - 1].object;
          if (array is null) {
            throw failed(address, "clone the array");
          }
          save(address, top);
          auto copy = newArray(array.type, array.slots.length);
          copy.object.slots[] = array.slots[];
          slots[top - 1] = copy;
          break;
        }
        case Opcode.loadElement: {
          top--;
          auto array = slots[top - 1].object;
          const index = slots[top].integer;
          if (array is null || cast(ulong) index >= array.slots.length) {
            throw badElement(address, array, index, "load from the array");
          }
          slots[top - 1] = array.slots[cast(size_t) index];
          break;
        }
        case Opcode.storeElement, Opcode.storeReference: {
          top -= 3;
          auto array = slots[top].object;
          const index = slots[top + 1].integer;
          if (array is null || cast(ulong) index >= array.slots.length) {
            throw badElement(address, array, index, "store to the array");
          }
          if (instruction.opcode == Opcode.storeReference) {
            auto value = slots[top + 2].object;
            if (value !is null && value.type.index != array.type.element
                && !isInstance(value, _program.classes[array.type.element])) {
              save(address, top);
              throw raised("ArrayStoreException", value.type.qualifiedName);
            }
          }
          array.slots[cast(size_t) index] = slots[top + 2];
          break;
        }

        case Opcode.addInt: top--; slots[top - 1].integer = cast(int)(slots[top - 1].integer + slots[top].integer); break;
        case Opcode.subtractInt: top--; slots[top - 1].integer = cast(int)(slots[top - 1].integer - slots[top].integer); break;
        case Opcode.multiplyInt: top--; slots[top - 1].integer = cast(int)(slots[top - 1].integer * slots[top].integer); break;
        case Opcode.divideInt:
          top--;
          checkDivisor(slots[top].integer, address);
          slots[top - 1].integer = cast(int) divide(slots[top - 1].integer, slots[top].integer);
          break;
        case Opcode.remainderInt, Opcode.remainderLong:
          top--;
          checkDivisor(slots[top].integer, address);
          slots[top - 1].integer = remainder(slots[top - 1].integer, slots[top].integer);
          break;
        case Opcode.negateInt: slots[top - 1].integer = cast(int)(0 - slots[top - 1].integer); break;
        case Opcode.shiftLeftInt:
          top--;
          slots[top - 1].integer = cast(int)(slots[top - 1].integer << (slots[top].integer & 31));
          break;
        case Opcode.shiftRightInt: top--; slots[top - 1].integer = slots[top - 1].integer >> (slots[top].integer & 31); break;
        case Opcode.shiftRightUnsignedInt:
          top--;
          slots[top - 1].integer = cast(int)(cast(uint) slots[top - 1].integer >>> (slots[top].integer & 31));
          break;
        case Opcode.addLong: top--; slots[top - 1].integer += slots[top].integer; break;
        case Opcode.subtractLong: top--; slots[top - 1].integer -= slots[top].integer; break;
        case Opcode.multiplyLong: top--; slots[top - 1].integer *= slots[top].integer; break;
        case Opcode.divideLong:
          top--;
          checkDivisor(slots[top].integer, address);
          slots[top - 1].integer = divide(slots[top - 1].integer, slots[top].integer);
          break;
        case Opcode.negateLong: slots[top - 1].integer = 0 - slots[top - 1].integer; break;
        case Opcode.shiftLeftLong: top--; slots[top - 1].integer <<= slots[top].integer & 63; break;
        case Opcode.shiftRightLong: top--; slots[top - 1].integer >>= slots[top].integer & 63; break;
        case Opcode.shiftRightUnsignedLong: top--; slots[top - 1].integer >>>= slots[top].integer & 63; break;
        case Opcode.and: top--; slots[top - 1].integer &= slots[top].integer; break;
        case Opcode.or: top--; slots[top - 1].integer |= slots[top].integer; break;
        case Opcode.xor: top--; slots[top - 1].integer ^= slots[top].integer; break;
        case Opcode.not: slots[top - 1].integer ^= 1; break;
        case Opcode.addDouble: top--; slots[top - 1].floating += slots[top].floating; break;
        case Opcode.subtractDouble: top--; slots[top - 1].floating -= slots[top].floating; break;
        case Opcode.multiplyDouble: top--; slots[top - 1].floating *= slots[top].floating; break;
        case Opcode.divideDouble: top--; slots[top - 1].floating /= slots[top].floating; break;
        case Opcode.remainderDouble:
          top--;
          slots[top - 1].floating = remainder(slots[top - 1].floating, slots[top].floating);
          break;
        case Opcode.negateDouble: slots[top - 1].floating = -slots[top - 1].floating; break;

        case Opcode.toByte: slots[top - 1].integer = cast(byte) slots[top - 1].integer; break;
        case Opcode.toShort: slots[top - 1].integer = cast(short) slots[top - 1].integer; break;
        case Opcode.toChar: slots[top - 1].integer = cast(ushort) slots[top - 1].integer; break;
        case Opcode.toInt: slots[top - 1].integer = cast(int) slots[top - 1].integer; break;
        case Opcode.longToFloat: slots[top - 1].floating = roundToFloat(slots[top - 1].integer); break;
        case Opcode.longToDouble: slots[top - 1].floating = cast(double) slots[top - 1].integer; break;
        case Opcode.doubleToFloat: slots[top - 1].floating = roundToFloat(slots[top - 1].floating); break;
        case Opcode.doubleToInt: slots[top - 1].integer = arithmetic.toInt(slots[top - 1].floating); break;
        case Opcode.doubleToLong: slots[top - 1].integer = arithmetic.toLong(slots[top - 1].floating); break;
        case Opcode.toText:
          save(address, top);
          if (a >= TypeKind.float_) {
            charge(floatTextCost);
          }
          slots[top - 1] = text(primitiveText(cast(TypeKind) a, slots[top - 1].integer, slots[top - 1].floating));
          break;
        case Opcode.concatenate:
          save(address, top);
          top -= a;
          slots[top] = concatenate(slots[top .. top + a]);
          top++;
          break;

        case Opcode.compareInteger:
          top--;
          slots[top - 1].integer = compare(cast(Comparison) a, slots[top - 1].integer, slots[top].integer);
          break;
        case Opcode.compareDouble:
          top--;
          slots[top - 1].integer = compare(cast(Comparison) a, slots[top - 1].floating, slots[top].floating);
          break;
        case Opcode.compareReference:
          top--;
          slots[top - 1] = Value.of(cast(long)((slots[top - 1].object is slots[top].object) == (a == Comparison.equal)));
          break;
        case Opcode.jump: address = a; break;
        case Opcode.jumpIfFalse:
          if (!slots[--top].integer) {
            address = a;
          }
          break;
        case Opcode.jumpIfTrue:
          if (slots[--top].integer) {
            address = a;
          }
          break;
        case Opcode.jumpInteger:
          top -= 2;
          if (!compare(cast(Comparison) instruction.b, slots[top].integer, slots[top + 1].integer)) {
            address = a;
          }
          break;
        case Opcode.jumpIntegerIf:
          top -= 2;
          if (compare(cast(Comparison) instruction.b, slots[top].integer, slots[top + 1].integer)) {
            address = a;
          }
          break;
        case Opcode.jumpDouble:
          top -= 2;
          if (!compare(cast(Comparison) instruction.b, slots[top].floating, slots[top + 1].floating)) {
            address = a;
          }
          break;
        case Opcode.jumpDoubleIf:
          top -= 2;
          if (compare(cast(Comparison) instruction.b, slots[top].floating, slots[top + 1].floating)) {
            address = a;
          }
          break;
        case Opcode.jumpReference:
          top -= 2;
          if ((slots[top].object is slots[top + 1].object) != (instruction.b == Comparison.equal)) {
            address = a;
          }
          break;
        case Opcode.jumpReferenceIf:
          top -= 2;
          if ((slots[top].object is slots[top + 1].object) == (instruction.b == Comparison.equal)) {
            address = a;
          }
          break;
        case Opcode.switchInteger: {
          const table = _program.tables[a];
          const target = slots[--top].integer in table.integers;
          address = target is null ? table.otherwise : *target;
          break;
        }
        case Opcode.switchText: {
          auto subject = cast(TextObject) slots[--top].object;
          if (subject is null) {
            throw failed(address, "use it in a switch");
          }
          charge(subject.text.length / 8);
          const table = _program.tables[a];
          const target = subject.text in table.texts;
          address = target is null ? table.otherwise : *target;
          break;
        }

        case Opcode.newObject: {
          if (!_initialized[a]) {
            save(address - 1, top);
            if (startInitializer(a, _frames[_depth - 1].base + slots.length)) {
              load();
              break;
            }
          }
          save(address, top);
          auto type = _program.classes[a];
          if (type.isThrowable) {
            slots[top++] = Value.of(newThrowable(type));
            break;
          }
          allocate(3 + type.fieldCount);
          slots[top++] = Value.of(type.isTextBuilder ? new TextBuilderObject(type)
            : type.isForeign ? new DInstance(type) : new HeapObject(type, type.fieldCount));
          break;
        }
        case Opcode.box:
          save(address, top);
          slots[top - 1] = box(cast(TypeKind) a, slots[top - 1]);
          break;
        case Opcode.unbox: {
          auto object = cast(BoxObject) slots[top - 1].object;
          if (object is null) {
            throw failed(address, "convert it to a primitive type");
          }
          slots[top - 1] = object.value;
          break;
        }
        case Opcode.checkCast: {
          auto object = slots[top - 1].object;
          if (object !is null && object.type.index != a && !isInstance(object, _program.classes[a])) {
            save(address, top);
            throw castFailed(object, _program.classes[a]);
          }
          break;
        }
        case Opcode.instanceOf: {
          auto object = slots[top - 1].object;
          slots[top - 1] = Value.of(cast(long)(object !is null && isInstance(object, _program.classes[a])));
          break;
        }
        case Opcode.classLiteral:
          save(address, top);
          slots[top++] = classObject(_program.classes[a]);
          break;

        case Opcode.invokeStatic, Opcode.invokeSpecial, Opcode.invokeVirtual: {
          int number = a;
          if (instruction.opcode == Opcode.invokeVirtual) {
            auto receiver = slots[top - 1 - instruction.b].object;
            if (receiver is null) {
              throw failed(address, "invoke \"" ~ _program.selectors[a] ~ "\"");
            }
            save(address, top);
            number = implementationOf(receiver.type, a);
          }
          auto target = _program.methods[number];
          const count = target.parameterCount;
          if (instruction.opcode == Opcode.invokeSpecial) {
            if (slots[top - count].object is null) {
              throw failed(address, "invoke \"" ~ target.name ~ "()\"");
            }
          } else if (instruction.opcode == Opcode.invokeStatic && !_initialized[target.classIndex]) {
            save(address - 1, top);
            if (startInitializer(target.classIndex, _frames[_depth - 1].base + slots.length)) {
              load();
              break;
            }
          }
          save(address, top);
          if (auto native = _natives[number]) {
            top -= count;
            _currentNative = number;
            auto result = native(this, slots[top .. top + count]);
            if (target.returnsValue) {
              slots[top++] = result;
            }
            break;
          }
          _frames[_depth - 1].top = top - count;
          enter(target, _frames[_depth - 1].base + top - count);
          load();
          break;
        }
        case Opcode.return_:
          if (--_depth == 0) {
            return Value.init;
          }
          load();
          break;
        case Opcode.returnValue: {
          auto result = slots[top - 1];
          if (--_depth == 0) {
            return result;
          }
          load();
          slots[top++] = result;
          break;
        }
        case Opcode.throw_: {
          auto error = slots[--top].object;
          if (error is null) {
            throw failed(address, "throw the exception");
          }
          save(address, top);
          if (!unwind(error)) {
            throw new RaisedException(error);
          }
          load();
          break;
        }
        case Opcode.checkNull:
          if (slots[top - 1].object is null) {
            throw failed(address, "use the object");
          }
          break;
      }
    }
  }

  /// Store the position, for operations that can fail or look at the frames.
  private void save(int address, size_t top) {
    auto frame = &_frames[_depth - 1];
    frame.address = address;
    frame.top = top;
  }

  private RaisedException failed(int address, string action) {
    _frames[_depth - 1].address = address;
    return isNull(action);
  }

  private RaisedException badElement(int address, HeapObject array, long index, string action) {
    _frames[_depth - 1].address = address;
    return array is null ? isNull(action) : outOfBounds(index, array.slots.length);
  }

  private void checkDivisor(long divisor, int address) {
    if (divisor == 0) {
      _frames[_depth - 1].address = address;
      throw raised("ArithmeticException", "/ by zero");
    }
  }

  private Value concatenate(Value[] parts) {
    size_t length;
    foreach (part; parts) {
      auto item = cast(TextObject) part.object;
      length += item is null ? 4 : item.text.length;
    }
    checkTextLength(length);
    charge(length / 32);
    auto result = new wchar[length];
    size_t position;
    foreach (part; parts) {
      auto item = cast(TextObject) part.object;
      const content = item is null ? "null"w : item.text;
      result[position .. position + content.length] = content[];
      position += content.length;
    }
    return text((() @trusted => cast(wstring) result)());
  }
}

/// Force the precision of float.
double roundToFloat(T)(T value) {
  import core.math : toPrec;

  static if (is(T == double)) {
    return toPrec!float(value);
  } else {
    return toPrec!float(cast(float) value);
  }
}
