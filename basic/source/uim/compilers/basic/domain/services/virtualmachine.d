module uim.compilers.basic.domain.services.virtualmachine;

import std.algorithm : min;
import std.array : Appender, appender;
import std.conv : to;
import std.math : abs, atan, cos, exp, floor, log, sin, sqrt, tan, trunc;
import std.string : indexOf, lastIndexOf, strip, stripLeft, stripRight, toLower, toUpper;
import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.exceptions;
import uim.compilers.basic.domain.services.arithmetic;
import uim.compilers.basic.domain.services.builtins;
import uim.compilers.basic.domain.services.texts;
import uim.compilers.basic.domain.types;

@safe:

/// Connects a running program to its surroundings.
struct MachineHost {
  void delegate(const(char)[] text) @safe write;
  bool delegate(out string line) @safe readLine; /// Returns false at the end of the input
  double delegate() @safe secondsSinceMidnight;
  void delegate() @safe checkpoint; /// Called regularly, may throw to abort the program
}

/// Executes bytecode inside of a sandbox. Every run needs a new instance.
struct VirtualMachine {
  private enum checkpointInterval = 65_536;
  private enum zoneWidth = 14;
  private enum outputBufferSize = 8192;

  private struct Frame {
    int returnAddress;
    size_t localBase;
    size_t arrayBase;
    size_t gosubBase;
    int procedure;
  }

  private Bytecode _program;
  private ExecutionLimits _limits;
  private MachineHost _host;

  private int _address;
  private Value[] _stack;
  private size_t _top;
  private Value[] _globals;
  private ArrayValue[] _globalArrays;
  private Value[] _locals;
  private size_t _localTop;
  private ArrayValue[] _localArrays;
  private size_t _arrayTop;
  private Stack!ArrayValue _arrayArguments;
  private Stack!Frame _frames;
  private Frame _frame;
  private Stack!int _gosubs;

  private ulong _steps;
  private ulong _nextCheckpoint;
  private size_t _cells;
  private size_t _textTotal;
  private size_t _outputBytes;
  private Appender!(char[]) _buffer;
  private size_t _column;
  private size_t _dataIndex;
  private ulong _randomState = 0x5DEECE66D;
  private double _lastRandom = 0;

  this(Bytecode program, ExecutionLimits limits, MachineHost host) {
    _program = program;
    _limits = limits;
    _host = host;
    _stack.length = 64;
    _locals.length = 64;
    _localArrays.length = 8;
  }

  /// Number of executed steps.
  ulong steps() const {
    return _steps;
  }

  /**
   * Execute the program until it ends.
   *
   * Throws: BasicRuntimeException with the source line, or
   *         LimitExceededException when the sandbox stops the program.
   */
  ExecutionStatus run() {
    scope (exit) flush();
    try {
      reserveCells(_program.procedures[0].localCount);
      _globals.length = _program.procedures[0].localCount;
      _globalArrays.length = _program.procedures[0].arrayCount;
      scheduleCheckpoint();
      return execute();
    } catch (BasicRuntimeException error) {
      if (error.sourceLine == 0 && _address > 0) {
        error.sourceLine = _program.lines[_address - 1];
      }
      throw error;
    }
  }

  private ExecutionStatus execute() {
    while (true) {
      if (++_steps >= _nextCheckpoint) {
        checkpoint();
      }
      const instruction = _program.code[_address++];
      const a = instruction.a;
      final switch (instruction.opcode) {
        case Opcode.pushNumber: push(Value(_program.numbers[a])); break;
        case Opcode.pushText: push(Value(_program.texts[a])); break;
        case Opcode.loadGlobal: push(_globals[a]); break;
        case Opcode.loadLocal: push(_locals[_frame.localBase + a]); break;
        case Opcode.storeGlobal: _globals[a] = pop(); break;
        case Opcode.storeLocal: _locals[_frame.localBase + a] = pop(); break;
        case Opcode.loadElement:
          auto array = arrayAt(a);
          const cell = cellIndex(array, instruction.b);
          push(array.cells[cell]);
          break;
        case Opcode.storeElement:
          auto value = pop();
          auto array = arrayAt(a);
          array.cells[cellIndex(array, instruction.b)] = value;
          break;
        case Opcode.dimArray: allocate(arrayAt(a), instruction.b, false); break;
        case Opcode.redimArray: allocate(arrayAt(a), instruction.b, true); break;
        case Opcode.toInteger: top.number = toInteger(top.number); break;

        case Opcode.add: { const right = popNumber(); top.number = checked(top.number + right); break; }
        case Opcode.subtract: { const right = popNumber(); top.number = checked(top.number - right); break; }
        case Opcode.multiply: { const right = popNumber(); top.number = checked(top.number * right); break; }
        case Opcode.divide: { const right = popNumber(); top.number = divide(top.number, right); break; }
        case Opcode.integerDivide: { const right = popNumber(); top.number = integerDivide(top.number, right); break; }
        case Opcode.modulo: { const right = popNumber(); top.number = modulo(top.number, right); break; }
        case Opcode.power: { const right = popNumber(); top.number = power(top.number, right); break; }
        case Opcode.negate: top.number = -top.number; break;
        case Opcode.concat:
          const right = pop().text;
          reserveText(top.text.length + right.length);
          top.text = top.text ~ right;
          break;
        case Opcode.compareNumbers: {
          const right = popNumber();
          top.number = truth(compare(cast(Comparison) a, top.number, right));
          break;
        }
        case Opcode.compareTexts: {
          const right = pop().text;
          charge(min(right.length, top.text.length));
          *(&top()) = Value(truth(compare(cast(Comparison) a, top.text, right)));
          break;
        }
        case Opcode.bitAnd: { const right = toInteger(popNumber()); top.number = toInteger(top.number) & right; break; }
        case Opcode.bitOr: { const right = toInteger(popNumber()); top.number = toInteger(top.number) | right; break; }
        case Opcode.bitXor: { const right = toInteger(popNumber()); top.number = toInteger(top.number) ^ right; break; }
        case Opcode.bitNot: top.number = ~toInteger(top.number); break;

        case Opcode.jump: _address = a; break;
        case Opcode.jumpIfFalse:
          if (popNumber() == 0) {
            _address = a;
          }
          break;
        case Opcode.jumpUnless: {
          const right = popNumber();
          const left = popNumber();
          if (!compare(cast(Comparison) instruction.b, left, right)) {
            _address = a;
          }
          break;
        }
        case Opcode.forTest: {
          const step = popNumber();
          const limit = popNumber();
          const value = popNumber();
          if (step >= 0 ? value > limit : value < limit) {
            _address = a;
          }
          break;
        }
        case Opcode.gosub: enterGosub(a); break;
        case Opcode.gosubReturn:
          if (_gosubs.length <= _frame.gosubBase) {
            throw new BasicRuntimeException("RETURN without GOSUB");
          }
          _address = _gosubs.pop();
          break;
        case Opcode.onJump: {
          const selected = toInteger(popNumber());
          const table = _program.jumpTables[a];
          if (selected < 0) {
            throw new BasicRuntimeException("Illegal function call");
          }
          if (selected >= 1 && selected <= table.length) {
            if (instruction.b) {
              enterGosub(table[selected - 1]);
            } else {
              _address = table[selected - 1];
            }
          }
          break;
        }
        case Opcode.call: enterProcedure(a); break;
        case Opcode.pushArray: _arrayArguments.push(arrayAt(a)); break;
        case Opcode.leave: leaveProcedure(); break;
        case Opcode.builtin: callBuiltin(cast(Builtin) a, instruction.b); break;

        case Opcode.printNumber: printNumber(popNumber()); break;
        case Opcode.printText: print(pop().text); break;
        case Opcode.printZone: printSpaces(zoneWidth - _column % zoneWidth); break;
        case Opcode.printNewline: print("\n"); break;
        case Opcode.printTab: {
          const column = toInteger(popNumber());
          const target = column < 1 ? 0 : column - 1;
          if (_column > target) {
            print("\n");
          }
          printSpaces(target - _column);
          break;
        }
        case Opcode.printSpaces: {
          const count = toInteger(popNumber());
          printSpaces(count < 0 ? 0 : count);
          break;
        }
        case Opcode.input: input(_program.texts[a], _program.texts[instruction.b]); break;
        case Opcode.lineInput: push(Value(readLine(_program.texts[a]))); break;

        case Opcode.readNumber: {
          const item = nextData();
          double value;
          // An empty item counts as zero
          if (item.quoted || (item.text.length && !parseNumber(item.text, value))) {
            throw new BasicRuntimeException("DATA item '" ~ item.text ~ "' is not a number");
          }
          push(Value(item.text.length ? value : 0.0));
          break;
        }
        case Opcode.readText: push(Value(nextData().text)); break;
        case Opcode.restore: _dataIndex = a; break;
        case Opcode.randomize: seedRandom(popNumber()); break;
        case Opcode.stop: return ExecutionStatus.stopped;
        case Opcode.end: return ExecutionStatus.completed;
      }
    }
  }

  // Sandbox

  private void scheduleCheckpoint() {
    _nextCheckpoint = min(_steps + checkpointInterval, _limits.maxSteps);
  }

  private void checkpoint() {
    if (_steps >= _limits.maxSteps) {
      throw new LimitExceededException("The program took too many steps");
    }
    flush();
    if (_host.checkpoint !is null) {
      _host.checkpoint();
    }
    scheduleCheckpoint();
  }

  /// Account for work that depends on the length of a string.
  private void charge(size_t bytes) {
    _steps += bytes / 64;
  }

  private void reserveText(size_t bytes) {
    if (bytes > _limits.maxTextBytes) {
      throw new LimitExceededException("The string is too long");
    }
    _textTotal += bytes;
    if (_textTotal > _limits.maxTextTotal) {
      throw new LimitExceededException("The program created too many strings");
    }
    charge(bytes);
  }

  private void reserveCells(size_t count) {
    if (count > _limits.maxCells - _cells) {
      throw new LimitExceededException("The program needs too much memory");
    }
    _cells += count;
  }

  // Evaluation stack

  private void push(Value value) {
    if (_top == _stack.length) {
      _stack.length *= 2;
    }
    _stack[_top++] = value;
  }

  private Value pop() {
    return _stack[--_top];
  }

  private double popNumber() {
    return _stack[--_top].number;
  }

  private ref Value top() return {
    return _stack[_top - 1];
  }

  // Arrays

  private ArrayValue arrayAt(int operand) {
    auto slot = operand >= 0 ? &_globalArrays[operand] : &_localArrays[_frame.arrayBase + ~operand];
    if (*slot is null) {
      *slot = new ArrayValue;
    }
    return *slot;
  }

  private size_t cellIndex(ArrayValue array, int rank) {
    if (!array.isAllocated) {
      auto lower = new int[rank];
      auto extent = new int[rank];
      extent[] = 11;
      setBounds(array, lower, extent);
    }
    if (array.extent.length != rank) {
      throw new BasicRuntimeException("Wrong number of dimensions");
    }
    size_t cell;
    foreach (i; 0 .. rank) {
      const index = cast(long) _stack[_top - rank + i].number - array.lower[i];
      if (index < 0 || index >= array.extent[i]) {
        throw new BasicRuntimeException("Subscript out of range");
      }
      cell = cell * array.extent[i] + cast(size_t) index;
    }
    _top -= rank;
    return cell;
  }

  private void allocate(ArrayValue array, int rank, bool replace) {
    if (array.isAllocated && !replace) {
      throw new BasicRuntimeException("The array is already dimensioned");
    }
    auto lower = new int[rank];
    auto extent = new int[rank];
    foreach_reverse (i; 0 .. rank) {
      const to = cast(long) popNumber();
      const from = cast(long) popNumber();
      if (to < from) {
        throw new BasicRuntimeException("Subscript out of range");
      }
      if (to - from >= int.max) {
        throw new LimitExceededException("The program needs too much memory");
      }
      lower[i] = cast(int) from;
      extent[i] = cast(int)(to - from + 1);
    }
    setBounds(array, lower, extent);
  }

  private void setBounds(ArrayValue array, int[] lower, int[] extent) {
    _cells -= array.cells.length;
    array.cells = null;
    array.extent = null;

    size_t count = 1;
    foreach (length; extent) {
      // Division avoids an overflow of the product
      if (count > _limits.maxCells / length) {
        throw new LimitExceededException("The program needs too much memory");
      }
      count *= length;
    }
    reserveCells(count);
    charge(count * Value.sizeof);
    array.lower = lower;
    array.extent = extent;
    array.cells = new Value[count];
  }

  // Procedures

  private void enterGosub(int address) {
    if (_gosubs.length + _frames.length >= _limits.maxCallDepth) {
      throw new LimitExceededException("Too many nested calls");
    }
    _gosubs.push(_address);
    _address = address;
  }

  private void enterProcedure(int index) {
    if (_gosubs.length + _frames.length >= _limits.maxCallDepth) {
      throw new LimitExceededException("Too many nested calls");
    }
    const procedure = _program.procedures[index];
    reserveCells(procedure.localCount);
    charge(procedure.localCount * Value.sizeof);
    _frames.push(_frame);
    _frame = Frame(_address, _localTop, _arrayTop, _gosubs.length, index);

    const localEnd = _localTop + procedure.localCount;
    if (localEnd > _locals.length) {
      _locals.length = localEnd * 2;
    }
    _top -= procedure.parameterCount;
    _locals[_localTop .. _localTop + procedure.parameterCount] = _stack[_top .. _top + procedure.parameterCount];
    _locals[_localTop + procedure.parameterCount .. localEnd] = Value.init;
    _localTop = localEnd;

    const arrayEnd = _arrayTop + procedure.arrayCount;
    if (arrayEnd > _localArrays.length) {
      _localArrays.length = arrayEnd * 2;
    }
    _localArrays[_arrayTop .. _arrayTop + procedure.arrayParameterCount] 
      = _arrayArguments.top(procedure.arrayParameterCount);
    _arrayArguments.truncate(_arrayArguments.length - procedure.arrayParameterCount);
    _localArrays[_arrayTop + procedure.arrayParameterCount .. arrayEnd] = null;
    _arrayTop = arrayEnd;

    _address = procedure.entry;
  }

  private void leaveProcedure() {
    const procedure = _program.procedures[_frame.procedure];
    if (procedure.resultSlot >= 0) {
      push(_locals[_frame.localBase + procedure.resultSlot]);
    }
    foreach (ref array; _localArrays[_frame.arrayBase + procedure.arrayParameterCount .. _arrayTop]) {
      if (array !is null) {
        _cells -= array.cells.length;
        array = null;
      }
    }
    _cells -= procedure.localCount;
    _localTop = _frame.localBase;
    _arrayTop = _frame.arrayBase;
    _gosubs.truncate(_frame.gosubBase);
    _address = _frame.returnAddress;
    _frame = _frames.pop();
  }

  // Input and output

  private void flush() {
    if (_buffer.data.length) {
      _host.write(_buffer.data);
      _buffer = appender!(char[]);
    }
  }

  private void print(string text) {
    _outputBytes += text.length;
    if (_outputBytes > _limits.maxOutputBytes) {
      throw new LimitExceededException("The program printed too much");
    }
    charge(text.length);
    const newline = text.lastIndexOf('\n');
    _column = newline < 0 ? _column + characterCount(text) : characterCount(text[newline + 1 .. $]);
    _buffer ~= text;
    if (_buffer.data.length >= outputBufferSize) {
      flush();
    }
  }

  private void printNumber(double value) {
    const text = formatNumber(value);
    print((text[0] == '-' ? "" : " ") ~ text ~ " ");
  }

  private void printSpaces(size_t count) {
    print(spaces(count));
  }

  private string spaces(size_t count) {
    import std.array : replicate;

    reserveText(count);
    return " ".replicate(count);
  }

  private string readLine(string prompt) {
    print(prompt);
    flush();
    string line;
    if (!_host.readLine(line)) {
      throw new BasicRuntimeException("Input past the end of the available input");
    }
    reserveText(line.length);
    _column = 0;
    return sanitized(line);
  }

  private static string sanitized(string line) {
    import std.encoding : isValid, sanitize;

    return (() @trusted => isValid(line) ? line : sanitize(line))();
  }

  private void input(string prompt, string fields) {
    while (true) {
      const parts = splitFields(readLine(prompt));
      if (parts.length == fields.length) {
        const start = _top;
        bool isComplete = true;
        foreach (i, field; fields) {
          double value = 0;
          if (field == 'S') {
            push(Value(parts[i]));
            continue;
          }
          if (parts[i].length && !parseNumber(parts[i], value)) {
            isComplete = false;
            break;
          }
          if (field == 'I') {
            if (abs(value) > int.max) {
              isComplete = false;
              break;
            }
            value = toInteger(value);
          }
          push(Value(parts[i].length ? value : 0.0));
        }
        if (isComplete) {
          return;
        }
        _top = start;
      }
      print("?Redo from start\n");
    }
  }

  /// Split at commas, quoted fields may contain them.
  private static string[] splitFields(string line) {
    string[] fields;
    while (true) {
      line = line.stripLeft;
      ptrdiff_t end;
      if (line.length && line[0] == '"') {
        const quote = line[1 .. $].indexOf('"');
        const close = quote < 0 ? line.length : quote + 1;
        fields ~= line[1 .. close];
        line = quote < 0 ? null : line[close + 1 .. $];
        end = line.indexOf(',');
      } else {
        end = line.indexOf(',');
        fields ~= line[0 .. end < 0 ? $ : end].strip;
      }
      if (end < 0) {
        return fields;
      }
      line = line[end + 1 .. $];
    }
  }

  private DataItem nextData() {
    if (_dataIndex >= _program.data.length) {
      throw new BasicRuntimeException("Out of DATA");
    }
    return _program.data[_dataIndex++];
  }

  // Built-in functions

  private void seedRandom(double seed) {
    _randomState = (() @trusted => *cast(ulong*)&seed)() ^ 0x5DEECE66D;
  }

  private double random() {
    // SplitMix64
    _randomState += 0x9E3779B97F4A7C15;
    ulong z = _randomState;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EB;
    z ^= z >> 31;
    return _lastRandom = (z >> 11) * 0x1.0p-53;
  }

  private static size_t count(double value) {
    const result = toInteger(value);
    if (result < 0) {
      throw new BasicRuntimeException("Illegal function call");
    }
    return result;
  }

  private void setText(string text) {
    *(&top()) = Value(text);
  }

  private void setNumber(double number) {
    *(&top()) = Value(number);
  }

  private void callBuiltin(Builtin builtin, int argumentCount) {
    if (_top > 0) {
      charge(top.text.length);
    }
    final switch (builtin) {
      case Builtin.abs: top.number = abs(top.number); break;
      case Builtin.atn: top.number = atan(top.number); break;
      case Builtin.cint: top.number = toInteger(top.number); break;
      case Builtin.cos: top.number = cos(top.number); break;
      case Builtin.exp: top.number = checked(exp(top.number)); break;
      case Builtin.fix: top.number = trunc(top.number); break;
      case Builtin.int_: top.number = floor(top.number); break;
      case Builtin.sgn: top.number = (top.number > 0) - (top.number < 0); break;
      case Builtin.sin: top.number = sin(top.number); break;
      case Builtin.tan: top.number = checked(tan(top.number)); break;
      case Builtin.log:
        if (top.number <= 0) {
          throw new BasicRuntimeException("Illegal function call");
        }
        top.number = log(top.number);
        break;
      case Builtin.sqr:
        if (top.number < 0) {
          throw new BasicRuntimeException("Illegal function call");
        }
        top.number = sqrt(top.number);
        break;
      case Builtin.rnd:
        const argument = argumentCount ? popNumber() : 1;
        if (argument < 0) {
          seedRandom(argument);
        }
        push(Value(argument == 0 ? _lastRandom : random()));
        break;
      case Builtin.timer: push(Value(_host.secondsSinceMidnight())); break;

      case Builtin.asc:
        import std.utf : decode;

        if (top.text.length == 0) {
          throw new BasicRuntimeException("Illegal function call");
        }
        size_t index;
        const text = top.text;
        setNumber(decode(text, index));
        break;
      case Builtin.chr:
        import std.utf : isValidDchar;

        const code = count(top.number);
        if (!isValidDchar(cast(dchar) code)) {
          throw new BasicRuntimeException("Illegal function call");
        }
        setText((cast(dchar) code).to!string);
        break;
      case Builtin.hex: setText((cast(uint) toInteger(top.number)).to!string(16)); break;
      case Builtin.oct: setText((cast(uint) toInteger(top.number)).to!string(8)); break;
      case Builtin.len: setNumber(characterCount(top.text)); break;
      case Builtin.lcase: changeText!toLower(); break;
      case Builtin.ucase: changeText!toUpper(); break;
      case Builtin.ltrim: setText(top.text.stripLeft(" ")); break;
      case Builtin.rtrim: setText(top.text.stripRight(" ")); break;
      case Builtin.trim: setText(top.text.strip(" ")); break;
      case Builtin.str:
        const number = formatNumber(top.number);
        setText(number[0] == '-' ? number : " " ~ number);
        break;
      case Builtin.val: setNumber(leadingNumber(top.text)); break;
      case Builtin.space: setText(spaces(count(top.number))); break;
      case Builtin.string_: {
        import std.array : replicate;
        import std.utf : isValidDchar;

        const code = count(popNumber());
        const length = count(top.number);
        if (!isValidDchar(cast(dchar) code)) {
          throw new BasicRuntimeException("Illegal function call");
        }
        const character = (cast(dchar) code).to!string;
        reserveText(length * character.length);
        setText(character.replicate(length));
        break;
      }
      case Builtin.left: {
        const length = count(popNumber());
        charge(top.text.length);
        setText(top.text[0 .. byteOffset(top.text, length)]);
        break;
      }
      case Builtin.right: {
        const length = count(popNumber());
        const text = top.text;
        charge(text.length);
        const total = characterCount(text);
        setText(length >= total ? text : text[byteOffset(text, total - length) .. $]);
        break;
      }
      case Builtin.mid: {
        const length = argumentCount == 3 ? count(popNumber()) : size_t.max;
        const start = count(popNumber());
        if (start == 0) {
          throw new BasicRuntimeException("Illegal function call");
        }
        const text = top.text;
        charge(text.length);
        const rest = text[byteOffset(text, start - 1) .. $];
        setText(rest[0 .. byteOffset(rest, length)]);
        break;
      }
      case Builtin.instr: {
        const needle = pop().text;
        const text = pop().text;
        const start = argumentCount == 3 ? count(popNumber()) : 1;
        if (start == 0) {
          throw new BasicRuntimeException("Illegal function call");
        }
        charge((text.length + needle.length) * 8);
        ptrdiff_t found = -1;
        if (start <= characterCount(text) || (start == 1 && needle.length == 0)) {
          found = findText(text, needle, byteOffset(text, start - 1));
        }
        push(Value(found < 0 ? 0.0 : characterCount(text[0 .. found]) + 1));
        break;
      }
    }
  }

  private void changeText(alias change)() {
    auto text = change(top.text);
    reserveText(text.length); // may be longer than before
    setText(text);
  }

  /// VAL reads as much of the text as possible.
  private static double leadingNumber(string text) {
    text = text.stripLeft;
    const isNegative = text.length > 0 && text[0] == '-';
    if (isNegative || (text.length && text[0] == '+')) {
      text = text[1 .. $];
    }
    const length = numberLength(text);
    if (length == 0) {
      return 0;
    }
    double value;
    if (!toNumber(text[0 .. length], value)) {
      throw new BasicRuntimeException("Overflow");
    }
    return isNegative ? -value : value;
  }
}
