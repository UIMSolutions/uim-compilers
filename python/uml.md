# UML

## Components

```mermaid
flowchart LR
  subgraph presentation
    cli
    web
    rest
    http
  end
  subgraph ports
    usecases["ICompileProgram<br>IRunProgram<br>IManagePrograms"]
    driven["IProgramRepository<br>ITextStorage<br>IConsole<br>IClock"]
  end
  web --> http
  rest --> http
  http --> usecases
  cli --> usecases
  application -. implements .-> usecases
  application --> driven
  application --> domain
  persistence -. implements .-> driven
  infrastructure -. implements .-> driven
```

## Compiler

```mermaid
classDiagram
  class Lexer { +tokenize() Token[] }
  class Parser { +parse() ProgramTree }
  class Analyzer { +analyze() }
  class CodeGenerator { +generate() Bytecode }
  class VirtualMachine { +run() ExecutionStatus }
  class MachineHost { write; readLine; secondsSinceEpoch; checkpoint }
  class ExecutionLimits { maxSteps; maxOutputBytes; maxCells; maxTextBytes; maxCallDepth }
  Lexer --> Parser : Token[]
  Parser --> Analyzer : ProgramTree
  Analyzer --> CodeGenerator : ProgramTree with Scopes
  CodeGenerator --> VirtualMachine : Bytecode
  Lexer --> DiagnosticBag
  Parser --> DiagnosticBag
  Analyzer --> DiagnosticBag
  VirtualMachine --> MachineHost
  VirtualMachine --> ExecutionLimits
```

## Values and frames

```mermaid
classDiagram
  class Value { kind; integer; floating; object }
  class HeapObject { <<abstract>> +visit(visitor) +cells() }
  class Frame { code; slots; cells; address }
  class Code { instructions; constants; children }
  class IteratorObject { <<abstract>> +next(value) bool }
  class RaisedException { value }
  Value --> HeapObject
  HeapObject <|-- TextObject
  HeapObject <|-- SequenceObject
  HeapObject <|-- TableObject
  HeapObject <|-- FunctionObject
  HeapObject <|-- ClassObject
  HeapObject <|-- InstanceObject
  HeapObject <|-- NativeObject
  HeapObject <|-- IteratorObject
  InstanceObject <|-- ExceptionObject
  IteratorObject <|-- GeneratorObject
  TableObject --> HashTable
  GeneratorObject --> Frame
  VirtualMachine --> Frame
  Frame --> Code
  FunctionObject --> Code
  RaisedException --> ExceptionObject
```

`visit` reaches all referenced values. The virtual machine uses it to measure the
memory that is still in use; the garbage collector of D releases the rest.

## Use cases and adapters

```mermaid
classDiagram
  class ICompileProgram { <<interface>> +compile(source) CompileResult }
  class IRunProgram { <<interface>> +run(source, console, limits, checkpoint) RunResult }
  class IManagePrograms { <<interface>> +list() +get(id) +save(id, title, source) +remove(id) }
  class IProgramRepository { <<interface>> +findAll() +findById(id) +save(program) +remove(id) }
  class ITextStorage { <<interface>> +keys() +read(key) +write(key, text) +remove(key) }
  class IConsole { <<interface>> +write(text) +readLine(line) }
  class Program { id; title; source; revision; +revise(title, source, now) }
  ICompileProgram <|.. CompileProgram
  IRunProgram <|.. RunProgram
  IManagePrograms <|.. ManagePrograms
  IProgramRepository <|.. MemoryProgramRepository
  IProgramRepository <|.. StorageProgramRepository
  ITextStorage <|.. FileStorage
  IConsole <|.. BufferedConsole
  IConsole <|.. TerminalConsole
  ManagePrograms --> IProgramRepository
  StorageProgramRepository --> ITextStorage
  RunProgram --> IConsole
  IProgramRepository --> Program
```

## Running a program over HTTP

```mermaid
sequenceDiagram
  participant Browser
  participant Guard
  participant Executor
  participant RunProgram
  participant VirtualMachine
  Browser->>Guard: POST /ui/run
  Guard->>Guard: check origin and token
  Guard->>Executor: run(source, input)
  Executor->>Executor: check concurrent runs
  Executor->>RunProgram: run(source, console, limits, checkpoint)
  RunProgram->>RunProgram: compile
  RunProgram->>VirtualMachine: run()
  loop at least every 65,536 steps
    VirtualMachine->>Executor: checkpoint()
    Note right of Executor: abort after the deadline,<br>let other requests run
  end
  VirtualMachine-->>RunProgram: status or error
  RunProgram-->>Executor: RunResult
  Executor-->>Browser: HTML fragment
```
