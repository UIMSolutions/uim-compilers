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
    driven["IProgramRepository<br>ITextStorage<br>IConsole<br>IClock<br>IFunctionLibrary"]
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
  class Parser { +parse() ProgramUnit[] }
  class Layouter { +addProgram(unit) Scope; +finish() }
  class CodeGenerator { +generate() Bytecode }
  class VirtualMachine { +run() ExecutionStatus }
  class MachineHost { write; readLine; now; checkpoint }
  class ExecutionLimits { maxSteps; maxOutputBytes; maxCells; maxTextLength; maxCallDepth }
  Lexer --> Parser : Token[]
  Parser --> CodeGenerator : ProgramUnit[]
  CodeGenerator --> Layouter : data items
  Layouter --> Pictures : PICTURE
  CodeGenerator --> VirtualMachine : Bytecode
  VirtualMachine --> Storage : read and write fields
  Storage --> Pictures : edited numbers
  VirtualMachine --> Decimal : calculations
  VirtualMachine --> Inspector : INSPECT
  VirtualMachine --> Functions : FUNCTION
  Lexer --> DiagnosticBag
  Parser --> DiagnosticBag
  Layouter --> DiagnosticBag
  CodeGenerator --> DiagnosticBag
  VirtualMachine --> MachineHost
  VirtualMachine --> ExecutionLimits
```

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
  class IFunctionLibrary { <<interface>> +functions() ExternalFunction[] }
  class ExternalFunction { name; parameters; +call(arguments) }
  IFunctionLibrary <|.. FunctionLibrary
  IFunctionLibrary --> ExternalFunction
  RunProgram --> IFunctionLibrary
  CompileProgram --> IFunctionLibrary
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
