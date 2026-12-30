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
  class Parser { +parse() SourceTree }
  class ClassTable { classes and their members, own and library }
  class TypeSystem { subtypes, conversions, inference }
  class Analyzer { +analyze() }
  class FlowAnalyzer { +checkMethod(method); +checkFinalFields(symbol) }
  class CodeGenerator { +generate() Bytecode }
  class VirtualMachine { +run() ExecutionStatus }
  class MachineHost { write; readLine; secondsSinceEpoch; checkpoint }
  class ExecutionLimits { maxSteps; maxOutputBytes; maxCells; maxTextLength; maxCallDepth }
  Lexer --> Parser : Token[]
  Parser --> ClassTable : SourceTree
  ClassTable --> Analyzer : ClassSymbol[]
  Analyzer --> TypeSystem
  TypeSystem --> ClassTable
  Analyzer --> FlowAnalyzer : each method
  Analyzer --> CodeGenerator : AnalyzedProgram
  CodeGenerator --> VirtualMachine : Bytecode
  VirtualMachine --> MachineHost
  VirtualMachine --> ExecutionLimits
```

All stages up to the flow analysis report to one `DiagnosticBag`. `library` provides the source text
of the Java library, which `ClassTable` parses class by class when a program needs it.

## Symbols and objects

```mermaid
classDiagram
  class Type { kind; symbol; arguments }
  class Holder { <<abstract>> }
  class ClassSymbol { fields; methods; superclass; interfaces }
  class RuntimeClass { fieldCount; initializer; implementations }
  class Code { instructions }
  class HeapObject { type; +cells() }
  Type --> ClassSymbol
  Holder <|-- ClassSymbol
  Holder <|-- LambdaHolder
  ClassSymbol ..> RuntimeClass : generated from
  RuntimeClass ..> Code : method numbers
  HeapObject --> RuntimeClass
  HeapObject <|-- TextObject
  HeapObject <|-- BoxObject
  HeapObject <|-- TextBuilderObject
  HeapObject <|-- ClassObject
```

The virtual machine measures from time to time how much memory is still in use;
the garbage collector of D releases the rest.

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
