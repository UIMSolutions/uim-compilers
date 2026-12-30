module uim.compilers.fortran.domain.services.virtualmachine;

import std.algorithm : min;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.domain.services.arithmetic;
import uim.compilers.fortran.domain.services.formatter;
import uim.compilers.fortran.domain.services.inputreader;
import uim.compilers.fortran.domain.services.intrinsics;
import uim.compilers.fortran.domain.services.texts;
import uim.compilers.fortran.domain.types;

@safe:

/// Functions the virtual machine needs from its environment.
struct MachineHost {
  void delegate(const(char)[] text) @safe write;
  bool delegate(out string line) @safe readLine;       /// Returns false at the end of the input
  double delegate() @safe secondsSinceMidnight;
  void delegate() @safe checkpoint;                    /// Called regularly, may throw to abort the program
}

private struct Frame {
  int procedure;
  size_t returnAddress;
  size_t base;      /// First local on the stack
  size_t arrayBase; /// First local array
}

/// Statement that is collecting its output.
private struct Record {
  const(FormatItem)[] format; /// null for list-directed output
  Constant[] items;
}

/// Executes bytecode within the given limits.
struct VirtualMachine {
  private enum stepsPerCheckpoint = 65_536;

  private Bytecode _program;
  private ExecutionLimits _limits;
  private MachineHost _host;

  private size_t _next;            /// Address of the next instruction
  private Value[] _stack;          /// Locals of all frames and temporary values
  private size_t _top;
  private size_t _base;
  private Value[] _globals;
  private ArrayValue[] _globalArrays;
  private ArrayValue[] _arrays;    /// Local arrays of all frames
  private size_t _arrayBase;
  private ArrayValue[] _arguments; /// Arrays for the next calls
  private Frame[] _frames;
  private Value _result;
  private Value[][] _lists;
  private Record[] _records;
  private InputReader[] _readers;
  private ReadStatus _status;
  private const(FormatItem)[][string] _formats;

  private ulong _granted;          /// Steps handed out so far
  private long _budget;            /// Steps left until the next checkpoint
  private size_t _cells;
  private size_t _outputBytes;
  private size_t _textBytes;
  private ulong _random = 0x9E3779B97F4A7C15;

  this(Bytecode program, ExecutionLimits limits, MachineHost host) {
    _program = program;
    _limits = limits;
    _host = host;
  }

  /// Executed steps
  ulong steps() const {
    return _granted - (_budget > 0 ? _budget : 0);
  }

  /// Run the program. Throws: FortranRuntimeException with the source line
  ExecutionStatus run() {
    try {
      _globals = new Value[_program.globalCount];
      reserve(_globals.length);
      foreach (layout; _program.globalArrays) {
        _globalArrays ~= createArray(layout);
      }
      enter(0);
      return execute();
    } catch (FortranRuntimeException error) {
      if (error.sourceLine == 0 && _next > 0) {
        error.sourceLine = _program.lines[_next - 1];
      }
      throw error;
    }
  }

  // Limits

  private void refill() {
    while (_budget < 0) {
      if (_host.checkpoint !is null) {
        _host.checkpoint();
      }
      const grant = min(_limits.maxSteps - _granted, stepsPerCheckpoint);
      if (grant == 0) {
        _budget = 0;
        throw new LimitExceededException("The program needs too many steps");
      }
      _granted += grant;
      _budget += grant;
    }
  }

  /// Count additional steps for expensive instructions.
  private void charge(size_t amount) {
    _budget -= amount;
    if (_budget < 0) {
      refill();
    }
  }

  private void reserve(size_t cells) {
    if (cells > _limits.maxCells - _cells) {
      throw new LimitExceededException("The program needs too much memory");
    }
    _cells += cells;
  }

  private void release(size_t cells) {
    _cells -= cells;
  }

  /// Check and count a new string.
  private string created(string text) {
    checkTextLength(text.length);
    _textBytes += text.length;
    if (_textBytes > _limits.maxTextTotal) {
      throw new LimitExceededException("The program creates too many strings");
    }
    charge(text.length / 16);
    return text;
  }

  private void checkTextLength(size_t length) {
    if (length > _limits.maxTextBytes) {
      throw new LimitExceededException("The string is too long");
    }
  }

  // Stack

  private void push(Value value) {
    if (_top == _stack.length) {
      _stack.length = _stack.length * 2;
    }
    _stack[_top++] = value;
  }

  private ref Value pop() return {
    return _stack[--_top];
  }

  private ref Value variable(int slot) return {
    return slot >= 0 ? _globals[slot] : _stack[_base + ~slot];
  }

  private ArrayValue array(int slot) {
    return slot >= 0 ? _globalArrays[slot] : _arrays[_arrayBase + ~slot];
  }

  /// Array whose elements can be used.
  private ArrayValue allocated(int slot) {
    auto result = array(slot);
    if (!result.isAllocated) {
      throw new FortranRuntimeException("The array is not allocated");
    }
    return result;
  }

  // Procedures

  private static ArrayValue createArray(ArrayLayout layout) {
    auto result = new ArrayValue;
    result.textLength = layout.textLength;
    return result;
  }

  /// Start a procedure whose scalar arguments are on the stack.
  private void enter(int index) {
    const procedure = &_program.procedures[index];
    if (_frames.length > _limits.maxCallDepth) {
      throw new LimitExceededException("Too many nested calls");
    }
    // Arrays need memory even while they are empty
    reserve(procedure.localCount + procedure.arrays.length);

    _frames ~= Frame(index, _next, _base, _arrayBase);
    _base = _top - procedure.parameterCount;
    const top = _base + procedure.localCount;
    if (top + 16 > _stack.length) {
      _stack.length = (top + 16) * 2;
    }
    _stack[_top .. top] = Value.init;
    _top = top;

    _arrayBase = _arrays.length;
    const parameters = procedure.arrayParameterCount;
    _arrays ~= _arguments[$ - parameters .. $];
    _arguments = _arguments[0 .. $ - parameters];
    (() @trusted => _arguments.assumeSafeAppend)();
    foreach (ref layout; procedure.arrays[parameters .. $]) {
      _arrays ~= createArray(layout);
    }
    _next = procedure.entry;
  }

  private void leave() {
    const frame = _frames[$ - 1];
    const procedure = &_program.procedures[frame.procedure];
    if (procedure.resultSlot >= 0) {
      _result = _stack[_base + procedure.resultSlot];
    }
    foreach (item; _arrays[_arrayBase + procedure.arrayParameterCount .. $]) {
      deallocate(item);
    }
    release(procedure.localCount + procedure.arrays.length);
    _arrays = _arrays[0 .. _arrayBase];
    (() @trusted => _arrays.assumeSafeAppend)();
    // The parameters stay on the stack for the caller
    _top = _base + procedure.parameterCount;
    _base = frame.base;
    _arrayBase = frame.arrayBase;
    _next = frame.returnAddress;
    _frames = _frames[0 .. $ - 1];
    (() @trusted => _frames.assumeSafeAppend)();
  }

  // Arrays

  private void allocate(ArrayValue target, long[] lower, long[] extent) {
    size_t size = 1;
    foreach (length; extent) {
      // Checked for every dimension, so that the product cannot overflow
      if (length > 0 && size > _limits.maxCells / length) {
        throw new LimitExceededException("The program needs too much memory");
      }
      size *= cast(size_t) length;
    }
    reserve(size);
    charge(size / 8);
    target.lower = lower;
    target.extent = extent;
    target.cells = new Value[size];
    target.isAllocated = true;
    target.isOwner = true;
    if (target.textLength > 0) {
      target.cells[] = Value.of(created(fit("", target.textLength)));
    }
  }

  private void deallocate(ArrayValue target) {
    if (target.isOwner) {
      release(target.cells.length);
    }
    target.cells = null;
    target.isAllocated = false;
    target.isOwner = false;
  }

  /// Pop pairs of lower and upper bounds.
  private void popBounds(int rank, out long[] lower, out long[] extent) {
    lower = new long[rank];
    extent = new long[rank];
    _top -= 2 * rank;
    foreach (i; 0 .. rank) {
      lower[i] = _stack[_top + 2 * i].integer;
      const upper = _stack[_top + 2 * i + 1].integer;
      extent[i] = upper < lower[i] ? 0 : add(subtract(upper, lower[i]), 1);
    }
  }

  private void viewArray(int slot, int rank, bool isOpen) {
    auto source = allocated(slot);
    auto result = new ArrayValue;
    popBounds(rank, result.lower, result.extent);
    size_t size = 1;
    foreach (i, ref length; result.extent) {
      if (isOpen && i + 1 == rank) {
        length = size ? source.cells.length / size : 0;
      }
      if (length > 0 && size > source.cells.length / length) {
        throw new FortranRuntimeException("The array argument is smaller than its declaration");
      }
      size *= cast(size_t) length;
    }
    share(result, source, size);
    _arrays[_arrayBase + ~slot] = result;
  }

  private void viewAssumed(int slot, int rank) {
    auto source = allocated(slot);
    auto result = new ArrayValue;
    result.lower = new long[rank];
    _top -= rank;
    foreach (i; 0 .. rank) {
      result.lower[i] = _stack[_top + i].integer;
    }
    result.extent = source.extent;
    share(result, source, source.cells.length);
    _arrays[_arrayBase + ~slot] = result;
  }

  private static void share(ArrayValue view, ArrayValue source, size_t size) {
    view.cells = source.cells[0 .. size];
    view.textLength = source.textLength;
    view.isAllocated = true;
  }

  /// Pop subscripts and return the element.
  private ref Value element(int slot, int rank) return {
    auto source = allocated(slot);
    if (rank == 1) {
      const index = cast(ulong) pop().integer - cast(ulong) source.lower[0];
      if (index >= source.cells.length) {
        outOfRange(cast(long)(index + cast(ulong) source.lower[0]), source, 0);
      }
      return source.cells[cast(size_t) index];
    }
    size_t offset;
    size_t factor = 1;
    _top -= rank;
    foreach (i; 0 .. rank) {
      const subscript = _stack[_top + i].integer;
      const index = cast(ulong) subscript - cast(ulong) source.lower[i];
      if (index >= source.extent[i]) {
        outOfRange(subscript, source, i);
      }
      offset += cast(size_t) index * factor;
      factor *= cast(size_t) source.extent[i];
    }
    return source.cells[offset];
  }

  /**
   * Pop the subscripts of an array section.
   *
   * Params:
   *   extent = shape of the section
   * Returns: offsets of its elements
   */
  private size_t[] popSection(const ArrayValue source, int rank, out long[] extent) {
    _top -= 4 * rank;
    size_t[] result = [0];
    size_t factor = 1;
    // From the last dimension to the first one, because the first one varies fastest
    foreach (dimension; 0 .. rank) {
      factor *= cast(size_t) source.extent[dimension];
    }
    foreach_reverse (dimension; 0 .. rank) {
      const values = _stack[_top + 4 * dimension .. _top + 4 * dimension + 4];
      const length = cast(size_t) source.extent[dimension];
      const offsets = subscriptOffsets(source, dimension, values);
      if (values[0].integer != SubscriptKind.index) {
        extent = cast(long) offsets.length ~ extent;
      }
      if (offsets.length > 0 && result.length > _limits.maxCells / offsets.length) {
        throw new LimitExceededException("The program needs too much memory");
      }
      // An empty dimension makes the whole section empty
      factor = length ? factor / length : 0;
      auto next = new size_t[result.length * offsets.length];
      charge(next.length);
      size_t position;
      foreach (base; result) {
        foreach (offset; offsets) {
          next[position++] = base + offset * factor;
        }
      }
      result = next;
    }
    return result;
  }

  /// Zero-based positions that a subscript selects in one dimension.
  private size_t[] subscriptOffsets(const ArrayValue source, size_t dimension, const(Value)[] values) {
    const lower = source.lower[dimension];
    const length = source.extent[dimension];

    size_t check(long subscript) {
      const index = cast(ulong) subscript - cast(ulong) lower;
      if (index >= length) {
        outOfRange(subscript, source, dimension);
      }
      return cast(size_t) index;
    }

    final switch (cast(SubscriptKind) values[0].integer) {
      case SubscriptKind.index:
        return [check(values[1].integer)];
      case SubscriptKind.list:
        const subscripts = allocated(cast(int) values[1].integer);
        charge(subscripts.cells.length);
        auto result = new size_t[subscripts.cells.length];
        foreach (i, ref cell; subscripts.cells) {
          result[i] = check(cell.integer);
        }
        return result;
      case SubscriptKind.range:
        const step = values[3].integer;
        if (step == 0) {
          throw new FortranRuntimeException("The step of an array section cannot be 0");
        }
        // Absent bounds always mean the first and the last element
        const first = values[1].integer == long.min ? lower : values[1].integer;
        const last = values[2].integer == long.min ? lower + length - 1 : values[2].integer;
        if (step > 0 ? first > last : first < last) {
          return null;
        }
        const count = divide(subtract(last, first), step);
        const start = check(first);
        check(add(first, multiply(count, step)));
        auto result = new size_t[cast(size_t) count + 1];
        charge(result.length);
        foreach (i, ref offset; result) {
          offset = cast(size_t)(cast(long) start + cast(long) i * step);
        }
        return result;
    }
  }

  private void loadSection(int slot, int rank, int target) {
    const source = allocated(slot);
    long[] extent;
    const offsets = popSection(source, rank, extent);
    auto result = array(target);
    auto lower = new long[extent.length];
    lower[] = 1;
    deallocate(result);
    // Known before the allocation, which fills strings with blanks
    result.textLength = -1;
    allocate(result, lower, extent);
    result.textLength = source.textLength;
    foreach (i, offset; offsets) {
      result.cells[i] = source.cells[offset];
    }
  }

  private void storeSection(int slot, int rank, int shape) {
    auto target = allocated(slot);
    long[] extent;
    const offsets = popSection(target, rank, extent);
    const values = popList();
    if (shape == noSlot ? extent != [cast(long) values.length] : extent != allocated(shape).extent) {
      throw new FortranRuntimeException("The arrays have different shapes");
    }
    foreach (i, offset; offsets) {
      target.cells[offset] = fitted(values[i], target);
    }
  }

  private void fillSection(int slot, int rank) {
    auto target = allocated(slot);
    long[] extent;
    const offsets = popSection(target, rank, extent);
    const value = fitted(pop(), target);
    foreach (offset; offsets) {
      target.cells[offset] = value;
    }
  }

  private static noreturn outOfRange(long subscript, const ArrayValue source, size_t dimension) {
    import std.conv : text;

    const lower = source.lower[dimension];
    throw new FortranRuntimeException(text("The subscript ", subscript, " is outside of ", lower, ":",
        lower + source.extent[dimension] - 1));
  }

  private Value fitted(Value value, const ArrayValue target) {
    if (target.textLength >= 0) {
      value.text = fitted(value.text, target.textLength);
    }
    return value;
  }

  private string fitted(string text, size_t length) {
    auto result = fit(text, length);
    return result.ptr is text.ptr ? result : created(result);
  }

  private void conform(const ArrayValue left, const ArrayValue right) {
    if (!left.hasShapeOf(right)) {
      throw new FortranRuntimeException("The arrays have different shapes");
    }
  }

  // Lists

  private void append(const(Value)[] values) {
    if (_lists[$ - 1].length + values.length > _limits.maxCells) {
      throw new LimitExceededException("The program needs too much memory");
    }
    _lists[$ - 1] ~= values;
  }

  private Value[] popList() {
    auto result = _lists[$ - 1];
    _lists = _lists[0 .. $ - 1];
    return result;
  }

  private void storeList(ArrayValue target, bool isAllocatable, int shape) {
    auto values = popList();
    charge(values.length);
    long[] extent = shape == noSlot ? [cast(long) values.length] : allocated(shape).extent.dup;
    if (!target.isAllocated || target.extent != extent) {
      if (!isAllocatable) {
        if (!target.isAllocated) {
          throw new FortranRuntimeException("The array is not allocated");
        }
        throw new FortranRuntimeException("The arrays have different shapes");
      }
      auto lower = new long[extent.length];
      lower[] = 1;
      deallocate(target);
      allocate(target, lower, extent);
    }
    foreach (i, ref cell; target.cells) {
      cell = fitted(values[i], target);
    }
  }

  private Value reduce(Reduction reduction, DataType type) {
    const values = popList();
    charge(values.length);
    const isReal = type == DataType.real_;
    long integer;
    double real_ = 0;
    final switch (reduction) {
      case Reduction.sum:
        foreach (ref value; values) {
          if (isReal) {
            real_ += value.real_;
          } else {
            integer = add(integer, value.integer);
          }
        }
        break;
      case Reduction.product:
        integer = 1;
        real_ = 1;
        foreach (ref value; values) {
          if (isReal) {
            real_ *= value.real_;
          } else {
            integer = multiply(integer, value.integer);
          }
        }
        break;
      case Reduction.maxval, Reduction.minval:
        // The standard defines the result for empty arrays as the opposite extreme
        const isMax = reduction == Reduction.maxval;
        integer = isMax ? long.min : long.max;
        real_ = isMax ? -double.max : double.max;
        foreach (ref value; values) {
          if (isReal) {
            real_ = (isMax ? value.real_ > real_ : value.real_ < real_) ? value.real_ : real_;
          } else {
            integer = (isMax ? value.integer > integer : value.integer < integer) ? value.integer : integer;
          }
        }
        break;
      case Reduction.count, Reduction.any, Reduction.all:
        foreach (ref value; values) {
          integer += value.integer;
        }
        if (reduction != Reduction.count) {
          integer = reduction == Reduction.any ? integer > 0 : integer == values.length;
        }
    }
    return isReal ? Value.of(checked(real_)) : Value.of(integer);
  }

  // Input and output

  private void startRecord(bool hasFormat) {
    Record record;
    if (hasFormat) {
      const text = pop().text;
      if (auto known = text in _formats) {
        record.format = *known;
      } else {
        charge(text.length);
        record.format = parseFormat(text);
        if (_formats.length < 1000) {
          _formats[text] = record.format;
        }
      }
      if (record.format is null) {
        record.format = [FormatItem('\'')]; // `()` is an empty line
      }
    }
    _records ~= record;
  }

  private void addItem(DataType type, Value value) {
    auto record = &_records[$ - 1];
    if (record.items.length >= _limits.maxCells) {
      throw new LimitExceededException("The program needs too much memory");
    }
    record.items ~= Constant(type, value);
  }

  private void finishRecord(WriteTarget target) {
    const record = _records[$ - 1];
    _records = _records[0 .. $ - 1];
    charge(record.items.length);
    const maxBytes = target == WriteTarget.text ? _limits.maxTextBytes : _limits.maxOutputBytes - _outputBytes;
    auto text = record.format !is null ? formatRecord(record.format, record.items, maxBytes)
      : target == WriteTarget.text && record.items.length == 1 && record.items[0].type != DataType.text
        ? " " ~ toText(record.items[0]) : formatList(record.items);
    if (target == WriteTarget.text) {
      push(Value.of(created(text)));
      return;
    }
    if (target == WriteTarget.line) {
      text ~= '\n';
    }
    write(text);
  }

  private void write(string text) {
    if (text.length > _limits.maxOutputBytes - _outputBytes) {
      throw new LimitExceededException("The program printed too much");
    }
    _outputBytes += text.length;
    charge(text.length / 16);
    _host.write(text);
  }

  private void startReading(bool isInternal, bool readsLines) {
    bool delegate(out string line) @safe nextLine = _host.readLine;
    if (isInternal) {
      nextLine = singleLine(pop().text);
    }
    _status = ReadStatus.success;
    _readers ~= InputReader(nextLine, readsLines);
  }

  private static bool delegate(out string line) @safe singleLine(string text) {
    bool isRead;
    return (out string line) {
      if (isRead) {
        return false;
      }
      isRead = true;
      line = text;
      return true;
    };
  }

  /// Returns false if the statement has to be aborted because of an error that is handled with IOSTAT.
  private bool readValue(DataType type, bool isHandled, out Value value) {
    auto reader = &_readers[$ - 1];
    _status = reader.read(type, value);
    if (_status == ReadStatus.success) {
      if (type == DataType.text) {
        value.text = created(value.text);
      }
      return true;
    }
    if (!isHandled) {
      failReading(type, reader.invalidText);
    }
    return false;
  }

  private noreturn failReading(DataType type, string invalidText) {
    throw new FortranRuntimeException(_status == ReadStatus.endOfFile ? "Reading past the end of the input"
        : "The input '" ~ invalidText ~ "' is not a value of type " ~ type.displayName);
  }

  private void finishReading(bool isHandled) {
    auto reader = _readers[$ - 1];
    _readers = _readers[0 .. $ - 1];
    if (_status == ReadStatus.success) {
      _status = reader.finish();
      if (_status != ReadStatus.success && !isHandled) {
        failReading(DataType.text, null);
      }
    }
  }

  // Strings

  /// Pop substring bounds, returns zero-based byte offsets in `text`.
  private void popRange(string text, out size_t from, out size_t to) {
    long upper = pop().integer;
    const lower = pop().integer;
    charge(text.length / 16);
    const length = cast(long) characterCount(text);
    if (upper == long.min) {
      upper = length;
    }
    if (upper < lower) {
      return;
    }
    if (lower < 1 || upper > length) {
      import std.conv : text_ = text;

      throw new FortranRuntimeException(text_("The substring ", lower, ":", upper, " is outside of 1:", length));
    }
    from = byteOffset(text, cast(size_t) lower - 1);
    to = from + byteOffset(text[from .. $], cast(size_t)(upper - lower + 1));
  }

  private Value callIntrinsic(Intrinsic function_, DataType type, const(Value)[] arguments) {
    if (function_ == Intrinsic.repeat) {
      const count = arguments[1].integer;
      const length = arguments[0].text.length;
      if (count < 0) {
        throw new FortranRuntimeException("REPEAT needs a non-negative count");
      }
      if (length > 0 && count > _limits.maxTextBytes / length) {
        throw new LimitExceededException("The string is too long");
      }
    }
    size_t bytes;
    if (type == DataType.text) {
      foreach (ref argument; arguments) {
        bytes += argument.text.length;
      }
      charge(bytes / 16);
    }
    auto result = evaluate(function_, type, arguments);
    if (result.text.length > 1) {
      created(result.text);
    }
    return result;
  }

  private double nextRandom() {
    // xorshift64*
    _random ^= _random >> 12;
    _random ^= _random << 25;
    _random ^= _random >> 27;
    return ((_random * 0x2545F4914F6CDD1D) >> 11) * 0x1p-53;
  }

  // Loops

  /// Returns false if the loop does not run at all.
  private bool startLoop(int counter, int slot) {
    const step = pop().integer;
    const end = pop().integer;
    const start = pop().integer;
    if (step == 0) {
      throw new FortranRuntimeException("The step of a DO loop cannot be 0");
    }
    variable(slot).integer = start;
    if (step > 0 ? start > end : start < end) {
      return false;
    }
    _stack[_base + counter].integer = add(divide(subtract(end, start), step), 1);
    _stack[_base + counter + 1].integer = step;
    return true;
  }

  private ExecutionStatus execute() {
    const code = _program.code;
    while (true) {
      if (--_budget < 0) {
        refill();
      }
      const instruction = code[_next++];
      const a = instruction.a;
      const b = instruction.b;
      final switch (instruction.opcode) {
        case Opcode.pushConstant: push(_program.constants[a].value); break;
        case Opcode.loadGlobal: push(_globals[a]); break;
        case Opcode.loadLocal: push(_stack[_base + a]); break;
        case Opcode.storeGlobal: _globals[a] = pop(); break;
        case Opcode.storeLocal: _stack[_base + a] = pop(); break;
        case Opcode.drop: _top--; break;

        case Opcode.loadElement: push(element(a, b)); break;
        case Opcode.storeElement:
          auto cell = &element(a, b);
          *cell = fitted(pop(), array(a));
          break;
        case Opcode.loadLinear: push(allocated(a).cells[cast(size_t) _stack[_base + b].integer]); break;
        case Opcode.declareArray, Opcode.allocateArray:
          long[] lower, extent;
          popBounds(b, lower, extent);
          if (array(a).isAllocated) {
            throw new FortranRuntimeException("The array is already allocated");
          }
          allocate(array(a), lower, extent);
          break;
        case Opcode.deallocateArray: deallocate(b ? array(a) : allocated(a)); break;
        case Opcode.viewArray: viewArray(a, b, instruction.c != 0); break;
        case Opcode.viewAssumed: viewAssumed(a, b); break;
        case Opcode.fillArray:
          auto target = allocated(a);
          charge(target.cells.length / 8);
          target.cells[] = fitted(pop(), target);
          break;
        case Opcode.loadSection: loadSection(a, b, instruction.c); break;
        case Opcode.storeSection: storeSection(a, b, instruction.c); break;
        case Opcode.fillSection: fillSection(a, b); break;
        case Opcode.conform: conform(allocated(a), allocated(b)); break;
        case Opcode.arraySize: push(Value.of(cast(long) allocated(a).cells.length)); break;
        case Opcode.arrayExtent, Opcode.arrayBound:
          const source = allocated(a);
          const dimension = pop().integer;
          if (dimension < 1 || dimension > source.extent.length) {
            throw new FortranRuntimeException("The array does not have this dimension");
          }
          const index = cast(size_t) dimension - 1;
          const extent = source.extent[index];
          // Empty dimensions have the bounds 1:0
          const lower = extent == 0 ? 1 : source.lower[index];
          push(Value.of(instruction.opcode == Opcode.arrayExtent ? extent : b ? lower + extent - 1 : lower));
          break;
        case Opcode.isAllocated: push(Value.of(array(a).isAllocated)); break;
        case Opcode.randomArray:
          auto target = allocated(a);
          charge(target.cells.length);
          foreach (ref cell; target.cells) {
            cell.real_ = nextRandom();
          }
          break;

        case Opcode.buildStart: _lists ~= null; break;
        case Opcode.buildAppend: 
          _top--;
          append(_stack[_top .. _top + 1]);
          break;
        case Opcode.buildArray:
          const cells = allocated(a).cells;
          charge(cells.length / 8);
          append(cells);
          break;
        case Opcode.buildStore: storeList(array(a), b != 0, instruction.c); break;
        case Opcode.buildReduce: push(reduce(cast(Reduction) a, cast(DataType) b)); break;

        case Opcode.toReal: _stack[_top - 1].real_ = cast(double) _stack[_top - 1].integer; break;
        case Opcode.toInteger: _stack[_top - 1].integer = truncate(_stack[_top - 1].real_); break;
        case Opcode.addInteger: integerOperation!add(); break;
        case Opcode.subtractInteger: integerOperation!subtract(); break;
        case Opcode.multiplyInteger: integerOperation!multiply(); break;
        case Opcode.divideInteger: integerOperation!divide(); break;
        case Opcode.powerInteger: integerOperation!power(); break;
        case Opcode.negateInteger: _stack[_top - 1].integer = subtract(0, _stack[_top - 1].integer); break;
        case Opcode.addReal: realOperation!add(); break;
        case Opcode.subtractReal: realOperation!subtract(); break;
        case Opcode.multiplyReal: realOperation!multiply(); break;
        case Opcode.divideReal: realOperation!divide(); break;
        case Opcode.powerReal: realOperation!power(); break;
        case Opcode.powerRealInteger:
          const exponent = pop().integer;
          _stack[_top - 1].real_ = power(_stack[_top - 1].real_, exponent);
          break;
        case Opcode.negateReal: _stack[_top - 1].real_ = -_stack[_top - 1].real_; break;
        case Opcode.concat:
          const right = pop().text;
          const left = _stack[_top - 1].text;
          checkTextLength(left.length + right.length);
          _stack[_top - 1].text = created(left ~ right);
          break;
        case Opcode.not: _stack[_top - 1].integer ^= 1; break;
        case Opcode.compare:
          _top -= 2;
          const holds = compare(cast(Comparison) a, cast(DataType) b, _stack[_top], _stack[_top + 1]);
          push(Value.of(holds));
          break;
        case Opcode.substring:
          const text = _stack[_top - 3].text;
          size_t from, to;
          popRange(text, from, to);
          _stack[_top - 1].text = text[from .. to];
          break;
        case Opcode.replaceText:
          const text = _stack[_top - 3].text;
          size_t from, to;
          popRange(text, from, to);
          _top--;
          const part = fit(_stack[_top - 1].text, characterCount(text[from .. to]));
          _stack[_top - 1].text = created(text[0 .. from] ~ part ~ text[to .. $]);
          break;
        case Opcode.fitText: _stack[_top - 1].text = fitted(_stack[_top - 1].text, a); break;
        case Opcode.fitLike:
          const length = characterCount(pop().text);
          _stack[_top - 1].text = fitted(_stack[_top - 1].text, length);
          break;
        case Opcode.intrinsic:
          _top -= b;
          push(callIntrinsic(cast(Intrinsic) a, cast(DataType) instruction.c, _stack[_top .. _top + b]));
          break;

        case Opcode.jump: _next = instruction.c; break;
        case Opcode.jumpIfFalse:
          if (pop().integer == 0) {
            _next = instruction.c;
          }
          break;
        case Opcode.jumpIfTrue:
          if (pop().integer != 0) {
            _next = instruction.c;
          }
          break;
        case Opcode.jumpCompare:
          _top -= 2;
          if (compare(cast(Comparison) a, cast(DataType) b, _stack[_top], _stack[_top + 1])) {
            _next = instruction.c;
          }
          break;
        case Opcode.doInit:
          if (!startLoop(a, b)) {
            _next = instruction.c;
          }
          break;
        case Opcode.doNext:
          variable(b).integer += _stack[_base + a + 1].integer;
          if (--_stack[_base + a].integer > 0) {
            _next = instruction.c;
          }
          break;

        case Opcode.pushArray: _arguments ~= array(a); break;
        case Opcode.call: enter(a); break;
        case Opcode.pushResult: push(_result); break;
        case Opcode.leave: leave(); break;

        case Opcode.writeStart: startRecord(a != 0); break;
        case Opcode.writeItem: addItem(cast(DataType) a, pop()); break;
        case Opcode.writeArray:
          const type = arrayType(a);
          foreach (ref cell; allocated(a).cells) {
            addItem(type, cell);
          }
          break;
        case Opcode.writeEnd: finishRecord(cast(WriteTarget) a); break;
        case Opcode.readStart: startReading(a != 0, b != 0); break;
        case Opcode.readItem:
          Value value;
          if (readValue(cast(DataType) a, instruction.c >= 0, value)) {
            push(value);
          } else {
            _next = instruction.c;
          }
          break;
        case Opcode.readArray:
          const type = arrayType(a);
          auto target = allocated(a);
          foreach (ref cell; target.cells) {
            Value value;
            if (!readValue(type, instruction.c >= 0, value)) {
              _next = instruction.c;
              break;
            }
            cell = fitted(value, target);
          }
          break;
        case Opcode.readEnd: finishReading(a != 0); break;
        case Opcode.pushStatus: push(Value.of(cast(long) _status)); break;

        case Opcode.random: push(Value.of(nextRandom())); break;
        case Opcode.randomSeed:
          _random = (cast(ulong)(_host.secondsSinceMidnight() * 1000) + 1) * 0x9E3779B97F4A7C15;
          break;
        case Opcode.clock: push(Value.of(_host.secondsSinceMidnight())); break;
        case Opcode.stop:
          const message = pop().text;
          if (a) {
            throw new FortranRuntimeException("ERROR STOP" ~ (message.length && message[0] != ' ' ? " " : "") ~ message);
          }
          if (message.length) {
            write("STOP" ~ (message[0] != ' ' ? " " : "") ~ message ~ "\n");
          }
          return ExecutionStatus.stopped;
        case Opcode.end: return ExecutionStatus.completed;
      }
    }
  }

  private DataType arrayType(int slot) {
    return slot >= 0 ? _program.globalArrays[slot].type
      : _program.procedures[_frames[$ - 1].procedure].arrays[~slot].type;
  }

  private void integerOperation(alias operation)() {
    const right = pop().integer;
    _stack[_top - 1].integer = operation(_stack[_top - 1].integer, right);
  }

  private void realOperation(alias operation)() {
    const right = pop().real_;
    _stack[_top - 1].real_ = operation(_stack[_top - 1].real_, right);
  }
}
