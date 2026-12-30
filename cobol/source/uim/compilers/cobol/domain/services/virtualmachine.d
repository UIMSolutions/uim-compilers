module uim.compilers.cobol.domain.services.virtualmachine;

import std.algorithm : min, sort, SwapStrategy;
import std.array : appender;
import std.datetime : SysTime;
import std.format : format;
import std.utf : byDchar, toUTF32;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.exceptions;
import uim.compilers.cobol.domain.services.functions;
import uim.compilers.cobol.domain.services.inspector;
import uim.compilers.cobol.domain.services.storage;
import uim.compilers.cobol.domain.services.texts;
import uim.compilers.cobol.domain.types;

@safe:

/// Functions the virtual machine needs from its environment.
struct MachineHost {
  void delegate(const(char)[] text) @safe write;
  bool delegate(out string line) @safe readLine; /// Returns false at the end of the input
  SysTime delegate() @safe now;
  void delegate() @safe checkpoint;              /// Called regularly, may throw to abort the program
}

/// Part of the storage.
private struct Place {
  size_t offset;
  size_t length;
}

private struct Frame {
  int procedure; /// Last performed procedure, -1 for a CALL
  int program;
  size_t returnAddress;
}

private struct Stack(T) {
  private T[] _items;
  private size_t _top;

  void push(T item) {
    if (_top == _items.length) {
      _items.length = _items.length ? _items.length * 2 : 32;
    }
    _items[_top++] = item;
  }

  T pop() {
    return _items[--_top];
  }

  ref T last() return {
    return _items[_top - 1];
  }
}

/// Executes bytecode within the given limits.
struct VirtualMachine {
  private enum stepsPerCheckpoint = 65_536;

  private Bytecode _program;
  private ExecutionLimits _limits;
  private MachineHost _host;

  private size_t _next;          /// Address of the next instruction
  private dchar[] _storage;
  private ptrdiff_t[] _arguments; /// Storage of the LINKAGE items, -1 if there is none
  private Decimal[] _slots;
  private const(dchar)[][] _textSlots;
  private Stack!Decimal _numbers;
  private Stack!(const(dchar)[]) _texts;
  private Stack!Place _places;
  private Frame[] _frames;
  private bool[] _isActive;      /// Programs that are running
  private Place[] _passed;       /// Arguments of the next CALL
  private bool _flag;
  private bool _catchesErrors;   /// Calculations set the flag instead of failing
  private bool _hasFailed;       /// The current calculation has no result

  private InspectRule[] _rules;
  private Place _target;         /// STRING
  private const(dchar)[] _source; /// UNSTRING
  private size_t _position;
  private const(dchar)[][] _delimiters;
  private bool[] _isRepeated;
  private const(dchar)[] _delimiter;
  private size_t _count;
  private long _parts;

  private ulong _granted;        /// Steps handed out so far
  private long _budget;          /// Steps left until the next checkpoint
  private size_t _outputBytes;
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

  /// Run the program. Throws: CobolRuntimeException with the source line
  ExecutionStatus run() {
    try {
      if (_program.storageLength > _limits.maxCells) {
        throw new LimitExceededException("The program needs too much memory");
      }
      charge(_program.storageLength / 16);
      _storage = new dchar[_program.storageLength];
      foreach (record; _program.records) {
        resetRecord(record);
      }
      _arguments = new ptrdiff_t[_program.argumentCount];
      _arguments[] = -1;
      _slots = new Decimal[_program.slotCount];
      _textSlots = new const(dchar)[][_program.textSlotCount];
      _isActive = new bool[_program.programs.length];
      _isActive[0] = true;
      _next = _program.programs[0].entry;
      return execute();
    } catch (CobolRuntimeException error) {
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

  private void checkTextLength(size_t length) {
    if (length > _limits.maxTextLength) {
      throw new LimitExceededException("The text is too long");
    }
    charge(length / 16);
  }

  // Storage

  private dchar[] cellsOf(Place place) {
    return _storage[place.offset .. place.offset + place.length];
  }

  /// Pop a place and return its characters.
  private dchar[] popCells() {
    const place = _places.pop();
    if (place.length > 256) {
      charge(place.length / 16);
    }
    return cellsOf(place);
  }

  private Place placeOf(int index, int distance) {
    const field = &_program.fields[index];
    size_t base;
    if (field.argument >= 0) {
      if (_arguments[field.argument] < 0) {
        throw new CobolRuntimeException("'" ~ field.name ~ "' is not an argument of this CALL");
      }
      base = _arguments[field.argument];
    }
    return Place(base + field.offset + distance, field.length);
  }

  private void resetRecord(int index) {
    const place = placeOf(index, 0);
    charge(place.length / 4);
    reset(_program.fields, index, cellsOf(place), true);
  }

  private long tableSize(int table) {
    const field = &_program.fields[table];
    if (field.sizeField < 0) {
      return field.occurs;
    }
    long size;
    const cells = cellsOf(placeOf(field.sizeField, 0));
    if (!decode(_program.fields[field.sizeField], cells).toLong(size) || size < 0 || size > field.occurs) {
      throw new CobolRuntimeException(format("The size %s of the table '%s' is larger than %s",
          size, field.name, field.occurs));
    }
    return size;
  }

  private long popInteger() {
    long result;
    if (!_numbers.pop().toLong(result)) {
      throw new CobolRuntimeException("The number is too large");
    }
    return result;
  }

  /// Pop the operands of a reference modification. Returns the start and the length.
  private Place popSlice(size_t available, bool hasLength) {
    const length = hasLength ? popInteger() : 0;
    const start = popInteger();
    if (start < 1 || start > available || (hasLength && (length < 1 || length > available - start + 1))) {
      throw new CobolRuntimeException(hasLength
        ? format("The part %s:%s is outside of the %s characters", start, length, available)
        : format("The part %s: is outside of the %s characters", start, available));
    }
    return Place(cast(size_t)(start - 1), hasLength ? cast(size_t) length : cast(size_t)(available - start + 1));
  }

  // Calculations

  private void fail(string message) {
    if (!_catchesErrors) {
      throw new CobolRuntimeException(message);
    }
    _hasFailed = true;
  }

  private void calculate(alias operation)() {
    const right = _numbers.pop();
    Decimal result;
    if (!operation(_numbers.last, right, result)) {
      fail("The result of the calculation is too large");
    }
    _numbers.last = result;
  }

  private void storeResult(int index, Place place, bool isRounded) {
    const field = &_program.fields[index];
    const number = _numbers.pop();
    if (_hasFailed) {
      // The receiver keeps its value
      _flag = true;
      return;
    }
    if (_catchesErrors) {
      import std.int128 : Int128;

      Int128 ignored;
      if (!fitNumber(number, field.digits, field.decimals, isRounded, ignored)) {
        _flag = true;
        return;
      }
    }
    if (!encode(*field, cellsOf(place), number, isRounded)) {
      _flag = true;
    }
  }

  // Execution

  private ExecutionStatus execute() {
    while (true) {
      if (--_budget < 0) {
        refill();
      }
      const instruction = _program.code[_next++];
      const a = instruction.a;
      final switch (instruction.opcode) {
        case Opcode.pushNumber:
          _numbers.push(_program.numbers[a]);
          break;
        case Opcode.pushText:
          _texts.push(_program.texts[a]);
          break;

        case Opcode.locate:
          _places.push(placeOf(a, instruction.b));
          break;
        case Opcode.index:
          const subscript = popInteger();
          const size = tableSize(a);
          if (subscript < 1 || subscript > size) {
            throw new CobolRuntimeException(format("The subscript %s of '%s' is outside of 1 to %s", subscript,
                _program.fields[a].name, size));
          }
          _places.last.offset += cast(size_t)(subscript - 1) * _program.fields[a].length;
          break;
        case Opcode.slice:
          const part = popSlice(_places.last.length, a == 1);
          _places.last.offset += part.offset;
          _places.last.length = part.length;
          break;
        case Opcode.sliceText:
          const part = popSlice(_texts.last.length, a == 1);
          _texts.last = _texts.last[part.offset .. part.offset + part.length];
          break;

        case Opcode.loadItem:
          _numbers.push(decode(_program.fields[a], cellsOf(placeOf(a, instruction.b))));
          break;
        case Opcode.loadNumber:
          _numbers.push(decode(_program.fields[a], cellsOf(_places.pop())));
          break;
        case Opcode.loadDigits:
          _texts.push(digitsText(_program.fields[a], cellsOf(_places.pop())));
          break;
        case Opcode.loadDisplay:
          _texts.push(displayText(_program.fields[a], cellsOf(_places.pop())));
          break;
        case Opcode.loadText:
          _texts.push(popCells());
          break;
        case Opcode.numberToText:
          _texts.push(_numbers.pop().toString.toUTF32);
          break;

        case Opcode.storeItem:
          storeResult(a, placeOf(a, instruction.b), instruction.c == 1);
          break;
        case Opcode.storeNumber:
          storeResult(a, _places.pop(), instruction.c == 1);
          break;
        case Opcode.moveNumber:
          encode(_program.fields[a], cellsOf(_places.pop()), _numbers.pop());
          break;
        case Opcode.moveText:
          auto cells = popCells();
          storeText(_program.fields[a], cells, _texts.pop());
          break;
        case Opcode.moveRaw:
          auto cells = popCells();
          storeRaw(cells, _texts.pop());
          break;
        case Opcode.fill:
          storeRepeated(popCells(), _program.texts[a]);
          break;
        case Opcode.initialize:
          const place = _places.pop();
          charge(place.length / 2);
          reset(_program.fields, a, cellsOf(place), false);
          break;
        case Opcode.resetStorage:
          resetRecord(a);
          break;

        case Opcode.add:
          calculate!(.add)();
          break;
        case Opcode.subtract:
          _numbers.last = _numbers.last.negated;
          calculate!(.add)();
          break;
        case Opcode.multiply:
          calculate!(.multiply)();
          break;
        case Opcode.divide:
          if (_numbers.last.isZero) {
            _numbers.pop();
            fail("Division by zero");
          } else {
            calculate!(.divide)();
          }
          break;
        case Opcode.power:
          calculate!(.power)();
          break;
        case Opcode.negate:
          _numbers.last = _numbers.last.negated;
          break;
        case Opcode.truncate:
          _numbers.last = _numbers.last.truncated(a);
          break;

        case Opcode.begin:
          _flag = _hasFailed = false;
          _catchesErrors = a == 1;
          break;
        case Opcode.finish:
          _hasFailed = _catchesErrors = false;
          break;

        case Opcode.jump:
          _next = instruction.c;
          break;
        case Opcode.jumpIfFlag:
          if (_flag) {
            _next = instruction.c;
          }
          break;
        case Opcode.jumpNumbers:
          const right = _numbers.pop();
          const left = _numbers.pop();
          if (holds(cast(Comparison) a, compareNumbers(left, right))) {
            _next = instruction.c;
          }
          break;
        case Opcode.jumpTexts:
          const right = _texts.pop();
          const left = _texts.pop();
          if (holds(cast(Comparison) a, compareTexts(left, right))) {
            _next = instruction.c;
          }
          break;
        case Opcode.jumpFill:
          if (holds(cast(Comparison) a, compareRepeated(_texts.pop(), _program.texts[instruction.b]))) {
            _next = instruction.c;
          }
          break;
        case Opcode.jumpClass:
          if (belongsToClass(cast(ClassKind) a, instruction.b)) {
            _next = instruction.c;
          }
          break;
        case Opcode.jumpNoClass:
          if (!belongsToClass(cast(ClassKind) a, instruction.b)) {
            _next = instruction.c;
          }
          break;
        case Opcode.loadSlot:
          _numbers.push(_slots[a]);
          break;
        case Opcode.storeSlot:
          _slots[a] = _numbers.pop();
          break;
        case Opcode.loadTextSlot:
          _texts.push(_textSlots[a]);
          break;
        case Opcode.storeTextSlot:
          _textSlots[a] = _texts.pop().dup;
          break;
        case Opcode.countDown:
          if (compareNumbers(_slots[a], Decimal(1)) >= 0) {
            .add(_slots[a], Decimal(-1), _slots[a]);
            _next = instruction.c;
          }
          break;
        case Opcode.tableSize:
          _numbers.push(Decimal(tableSize(a)));
          break;

        case Opcode.perform:
          pushFrame(Frame(a, -1, _next));
          _next = instruction.c;
          break;
        case Opcode.procedureEnd:
          if (_frames.length && _frames[$ - 1].procedure == a) {
            _next = _frames[$ - 1].returnAddress;
            popFrame();
          }
          break;
        case Opcode.passPlace:
          _passed ~= _places.pop();
          break;
        case Opcode.call:
          enter(a);
          break;
        case Opcode.leave:
          leave();
          break;
        case Opcode.stop:
          return ExecutionStatus.stopped;
        case Opcode.end:
          return ExecutionStatus.completed;

        case Opcode.display:
          display(a, instruction.b == 1);
          break;
        case Opcode.accept:
          accept(a, instruction.c);
          break;
        case Opcode.acceptSystem:
          _texts.push(systemValue(cast(SystemValue) a));
          break;
        case Opcode.trimText:
          _texts.last = _texts.last.withoutTrailingBlanks;
          break;
        case Opcode.callExternal:
          callExternal(_program.externals[a], instruction.c);
          break;
        case Opcode.callFunction:
          callFunction(functions[a], instruction.b, instruction.c);
          break;
        case Opcode.sort:
          sortTable(_program.sorts[a]);
          break;

        case Opcode.stringStart:
          _target = _places.pop();
          startAt(_target.length);
          break;
        case Opcode.stringAppend:
          appendString(a == 1);
          break;
        case Opcode.stringEnd, Opcode.unstringEnd:
          if (instruction.opcode == Opcode.unstringEnd && _position < _source.length) {
            _flag = true;
          }
          if (a == 1) {
            _numbers.push(Decimal(_position + 1L));
          }
          break;

        case Opcode.unstringStart:
          // The targets may be a part of the source
          _source = _texts.pop().dup;
          _delimiters = null;
          _isRepeated = null;
          _parts = 0;
          startAt(_source.length);
          break;
        case Opcode.unstringDelimiter:
          _delimiters ~= _texts.pop().dup;
          _isRepeated ~= a == 1;
          break;
        case Opcode.unstringNext:
          if (_flag || _position >= _source.length) {
            _next = instruction.c;
          } else {
            _texts.push(nextPart(a));
          }
          break;
        case Opcode.unstringDelimited:
          _texts.push(_delimiter);
          break;
        case Opcode.unstringCount:
          _numbers.push(Decimal(cast(long) _count));
          break;
        case Opcode.unstringTally:
          _numbers.push(Decimal(_parts));
          break;

        case Opcode.inspectPhrase:
          addRule(cast(InspectKind) a, instruction.b, instruction.c == 1);
          break;
        case Opcode.inspectTally:
          const counts = tally(inspected(), _rules);
          _rules = null;
          foreach_reverse (count; counts) {
            _numbers.push(Decimal(count));
          }
          break;
        case Opcode.inspectReplace:
          replaceAll(inspected(), _rules);
          _rules = null;
          break;
        case Opcode.inspectConvert:
          convert(instruction.b);
          break;
      }
    }
  }

  private bool belongsToClass(ClassKind kind, int field) {
    const cells = popCells();
    if (kind == ClassKind.numeric && field >= 0 && _program.fields[field].kind.isNumeric) {
      Decimal ignored;
      return tryDecode(_program.fields[field], cells, ignored);
    }
    return cells.belongsTo(kind);
  }

  // Calls

  private void pushFrame(Frame frame) {
    if (_frames.length >= _limits.maxCallDepth) {
      throw new LimitExceededException("There are too many nested PERFORM and CALL statements");
    }
    _frames ~= frame;
  }

  private void popFrame() {
    _frames = _frames[0 .. $ - 1];
    // This part of the array is not used by anyone else
    () @trusted { _frames.assumeSafeAppend(); }();
  }

  private void enter(int index) {
    const target = &_program.programs[index];
    if (_isActive[index]) {
      throw new CobolRuntimeException("The program '" ~ target.name ~ "' is already running");
    }
    foreach (i, parameter; target.parameters) {
      const field = &_program.fields[parameter];
      if (_passed[i].length < field.totalLength) {
        throw new CobolRuntimeException(format("The argument for '%s' has %s characters instead of %s",
            field.name, _passed[i].length, field.totalLength));
      }
    }
    foreach (i, parameter; target.parameters) {
      _arguments[_program.fields[parameter].argument] = _passed[i].offset;
    }
    _passed = null;
    pushFrame(Frame(-1, index, _next));
    _isActive[index] = true;
    _next = target.entry;
  }

  private void leave() {
    while (_frames[$ - 1].program < 0) {
      popFrame();
    }
    const frame = _frames[$ - 1];
    popFrame();
    _isActive[frame.program] = false;
    _next = frame.returnAddress;
  }

  // Input and output

  private void display(int count, bool hasLineEnding) {
    auto output = appender!string;
    foreach (text; _texts._items[_texts._top - count .. _texts._top]) {
      if (output.data.length + text.length > _limits.maxOutputBytes) {
        throw new LimitExceededException("The program printed too much");
      }
      charge(text.length / 16);
      output ~= text;
    }
    _texts._top -= count;
    if (hasLineEnding) {
      output ~= '\n';
    }
    if (output.data.length > _limits.maxOutputBytes - _outputBytes) {
      throw new LimitExceededException("The program printed too much");
    }
    _outputBytes += output.data.length;
    _host.write(output.data);
  }

  private void accept(int field, int atEnd) {
    auto cells = popCells();
    string line;
    if (_host.readLine is null || !_host.readLine(line)) {
      if (atEnd < 0) {
        throw new CobolRuntimeException("Reading past the end of the input");
      }
      _next = atEnd;
      return;
    }
    checkTextLength(line.length);
    // Invalid input is replaced instead of stopping the program
    dchar[] text;
    text.reserve(line.length);
    foreach (c; line.byDchar) {
      text ~= c;
    }
    if (field < 0 || _program.fields[field].kind == FieldKind.group) {
      storeRaw(cells, text);
      return;
    }
    Decimal number;
    if (_program.fields[field].kind.isNumeric && !parseNumber(text, false, number)) {
      throw new CobolRuntimeException("The input '" ~ line ~ "' is not a number");
    }
    storeText(_program.fields[field], cells, text);
  }

  private dstring systemValue(SystemValue value) {
    const now = _host.now();
    string text;
    final switch (value) {
      case SystemValue.date: text = format("%02d%02d%02d", now.year % 100, now.month, now.day); break;
      case SystemValue.longDate: text = format("%04d%02d%02d", now.year, now.month, now.day); break;
      case SystemValue.day: text = format("%02d%03d", now.year % 100, now.dayOfYear); break;
      case SystemValue.longDay: text = format("%04d%03d", now.year, now.dayOfYear); break;
      case SystemValue.dayOfWeek: text = format("%s", now.dayOfWeek == 0 ? 7 : cast(int) now.dayOfWeek); break;
      case SystemValue.time:
        text = format("%02d%02d%02d%02d", now.hour, now.minute, now.second, now.fracSecs.total!"msecs" / 10);
        break;
      case SystemValue.none: assert(false);
    }
    return text.toUTF32;
  }

  // Functions

  private void callExternal(ref ExternalFunction external, int atFailure) {
    auto arguments = new ExternalValue[external.parameters.length];
    size_t length;
    foreach_reverse (i, ref parameter; external.parameters) {
      if (parameter.isText) {
        arguments[i].text = _texts.pop();
        length += arguments[i].text.length;
      } else {
        arguments[i].number = _numbers.pop();
      }
    }
    checkTextLength(length);
    // D code is usually more expensive than an instruction, but nobody can measure it here
    charge(16 + length);

    ExternalValue result;
    try {
      result = external.call(arguments);
    } catch (LimitExceededException error) {
      throw error;
    } catch (Exception error) {
      if (atFailure < 0) {
        throw new CobolRuntimeException("The D function " ~ external.name ~ " failed: " ~ error.msg);
      }
      _next = atFailure;
      return;
    }
    if (external.hasResult) {
      pushExternal(result, external.givesText);
    }
    foreach (i, ref parameter; external.parameters) {
      if (parameter.isWritten) {
        pushExternal(arguments[i], parameter.isText);
      }
    }
  }

  private void pushExternal(ExternalValue value, bool isText) {
    if (isText) {
      checkTextLength(value.text.length);
      _texts.push(value.text);
    } else {
      _numbers.push(value.number);
    }
  }

  private void callFunction(const FunctionInfo info, int count, int option) {
    switch (info.id) {
      case FunctionId.currentDate:
        const minutes = _host.now().utcOffset.total!"minutes";
        const zone = format("%s%02d%02d", minutes < 0 ? '-' : '+', (minutes < 0 ? -minutes : minutes) / 60,
          (minutes < 0 ? -minutes : minutes) % 60);
        _texts.push(systemValue(SystemValue.longDate) ~ systemValue(SystemValue.time) ~ zone.toUTF32);
        return;
      case FunctionId.random:
        if (count == 1) {
          _random = (cast(ulong) popInteger() + 1) * 0x9E3779B97F4A7C15 | 1;
        }
        _random ^= _random << 13;
        _random ^= _random >> 7;
        _random ^= _random << 17;
        _numbers.push(Decimal(cast(long)((_random >> 1) % 1_000_000_000), 9));
        return;
      case FunctionId.char_:
        _texts.push([characterAt(_numbers.pop())]);
        return;
      default:
    }
    charge(count);
    if (!info.takesText) {
      auto arguments = _numbers._items[_numbers._top - count .. _numbers._top];
      _numbers._top -= count;
      _numbers.push(evaluateNumbers(info.id, arguments));
      return;
    }
    auto arguments = _texts._items[_texts._top - count .. _texts._top];
    size_t length;
    foreach (argument; arguments) {
      length += argument.length;
      checkTextLength(length);
    }
    _texts._top -= count;
    if (info.givesText) {
      _texts.push(transformTexts(info.id, arguments, option));
    } else {
      _numbers.push(evaluateText(info.id, arguments[0]));
    }
  }

  // Tables

  private void sortTable(const SortInfo info) {
    const field = &_program.fields[info.table];
    const count = cast(size_t) tableSize(info.table);
    const length = field.length;
    const start = _places.pop().offset;
    size_t rounds = 1;
    while (count >> rounds) {
      rounds++;
    }
    charge(count * rounds * (info.keys.length + 1) + count * length / 8);

    auto all = _storage[start .. start + count * length];
    const original = all.dup;
    auto order = new size_t[count];
    foreach (i, ref element; order) {
      element = i;
    }

    int compare(size_t left, size_t right) {
      foreach (key; info.keys) {
        const item = &_program.fields[key.field];
        const x = original[left * length + key.offset .. $][0 .. item.length];
        const y = original[right * length + key.offset .. $][0 .. item.length];
        const result = item.kind.isNumeric ? compareNumbers(decode(*item, x), decode(*item, y)) : compareTexts(x, y);
        if (result != 0) {
          return key.isDescending ? -result : result;
        }
      }
      return 0;
    }

    order.sort!((x, y) => compare(x, y) < 0, SwapStrategy.stable);
    foreach (i, element; order) {
      all[i * length .. (i + 1) * length] = original[element * length .. (element + 1) * length];
    }
  }

  // STRING and UNSTRING

  /// Pop the one-based start position.
  private void startAt(size_t length) {
    const position = popInteger();
    _flag = position < 1 || position > length;
    _position = position < 1 ? 0 : cast(size_t)(position - 1);
  }

  /// Zero-based position of a delimiter, or the length of the text.
  private size_t find(const(dchar)[] text, const(dchar)[] delimiter) {
    if (delimiter.length == 0) {
      return text.length;
    }
    charge(text.length / 16 * (1 + delimiter.length / 16));
    foreach (i; 0 .. text.length) {
      if (text[i] == delimiter[0] && text[i .. $].startsWithText(delimiter)) {
        return i;
      }
    }
    return text.length;
  }

  private void appendString(bool isDelimited) {
    const delimiter = isDelimited ? _texts.pop() : null;
    const(dchar)[] text = _texts.pop();
    if (_flag) {
      return;
    }
    if (isDelimited) {
      text = text[0 .. find(text, delimiter)];
    }
    const room = _target.length - _position;
    const length = min(room, text.length);
    charge(length / 16);
    storeRaw(_storage[_target.offset + _position .. $][0 .. length], text[0 .. length]);
    _position += length;
    _flag = length < text.length;
  }

  private const(dchar)[] nextPart(size_t size) {
    const rest = _source[_position .. $];
    _parts++;
    _delimiter = null;
    if (_delimiters.length == 0) {
      _count = min(size, rest.length);
      _position += _count;
      return rest[0 .. _count];
    }

    size_t end = rest.length;
    size_t found = _delimiters.length;
    foreach (i, delimiter; _delimiters) {
      // Only an earlier delimiter is of interest, so the first one wins at the same position
      const position = find(rest[0 .. min($, end + delimiter.length - (end > 0 && found < _delimiters.length))],
        delimiter);
      if (position < end) {
        end = position;
        found = i;
      }
    }
    _count = end;
    _position += end;
    if (found < _delimiters.length) {
      _delimiter = _delimiters[found];
      do {
        _position += _delimiter.length;
      } while (_isRepeated[found] && _source[_position .. $].startsWithText(_delimiter));
    }
    return rest[0 .. end];
  }

  // INSPECT

  private void addRule(InspectKind kind, int mark, bool hasReplacement) {
    InspectRule rule;
    rule.kind = kind;
    if (mark) {
      rule.hasMark = true;
      rule.isAfter = mark == 2;
      rule.mark = _texts.pop().dup;
    }
    if (hasReplacement) {
      rule.replacement = _texts.pop().dup;
    }
    if (kind != InspectKind.characters) {
      rule.pattern = _texts.pop().dup;
    }
    const length = kind == InspectKind.characters ? 1 : rule.pattern.length;
    if (hasReplacement && rule.replacement.length != length && rule.replacement.length != 1) {
      throw new CobolRuntimeException(format("INSPECT cannot replace %s characters by %s", length,
          rule.replacement.length));
    }
    _rules ~= rule;
  }

  /// Pop the text that INSPECT works on.
  private dchar[] inspected() {
    auto cells = popCells();
    size_t effort = 1;
    foreach (rule; _rules) {
      effort += 1 + (rule.pattern.length + rule.mark.length) / 4;
    }
    charge(cells.length / 4 * effort);
    return cells;
  }

  private void convert(int mark) {
    auto cells = popCells();
    const limit = mark ? _texts.pop() : null;
    const to = _texts.pop();
    const from = _texts.pop();
    if (to.length != from.length && to.length != 1) {
      throw new CobolRuntimeException(format("INSPECT cannot convert %s characters to %s", from.length, to.length));
    }
    charge(cells.length / 8 * (1 + (from.length + limit.length) / 4));
    // The operands may be a part of the target
    convertAll(cells, from.dup, to.dup, mark != 0, mark == 2, limit.dup);
  }
}
