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
    driven["IProgramRepository<br>ITextStorage<br>IResultWriter<br>IClock"]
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
  class Parser { +parse() Statement[] }
  class Binder { +bind(expression, scope) +bindQuery(query, scope) }
  class StatementBinder { +bindScript(statements) StatementPlan[] }
  class Catalog { tables; views }
  class Planner { +planSources(node, conditions) Step }
  class Engine { +run() }
  class Session { steps; memory; buffers; tables }
  class Storage { +insert() +update() +remove() +begin() +commit() +rollback() }
  class Table { schema; rows; indexes; checks }
  class EngineHost { beginResult; writeRow; endResult; writeMessage; now; checkpoint }
  Lexer --> Parser : Token[]
  Parser --> StatementBinder : Statement[]
  Binder <|-- StatementBinder
  Binder --> Catalog
  Binder --> Planner
  StatementBinder --> Engine : StatementPlan[]
  Engine --> Session
  Engine --> Storage
  Storage --> Session
  Session --> Table
  Session --> EngineHost
```

## Plans

```mermaid
classDiagram
  class StatementPlan { <<abstract>> +execute(session, storage) }
  class QueryPlan { <<abstract>> columns; +run(session, outer, sink) bool }
  class Step { <<abstract>> +run(frame, sink) bool }
  class LeafStep { <<abstract>> slot; filters }
  class BoundExpression { <<abstract>> kind; +evaluate(frame) Value }
  class Frame { outer; tuples }
  StatementPlan <|-- QueryStatementPlan
  StatementPlan <|-- InsertPlan
  StatementPlan <|-- UpdatePlan
  StatementPlan <|-- DeletePlan
  StatementPlan <|-- DefinitionPlan
  StatementPlan <|-- TransactionPlan
  QueryStatementPlan --> QueryPlan
  QueryPlan <|-- SelectPlan
  QueryPlan <|-- ValuesPlan
  QueryPlan <|-- SetPlan
  QueryPlan <|-- OrderPlan
  SelectPlan --> Step
  SelectPlan --> BoundExpression
  Step <|-- LeafStep
  Step <|-- LoopJoin
  Step <|-- HashJoin
  Step <|-- FilterStep
  LeafStep <|-- ScanStep
  LeafStep <|-- QueryStep
  LeafStep <|-- StoredStep
  StoredStep --> StoredQuery
  BoundExpression ..> Frame
```

Rows are pushed: every step sets the current rows of its tables in the frame and calls the next one, which
returns `false` to stop early. `StoredQuery` is a view or common table expression, calculated once per statement.

## Use cases and adapters

```mermaid
classDiagram
  class ICompileProgram { <<interface>> +compile(source) CompileResult }
  class IRunProgram { <<interface>> +run(source, writer, limits, checkpoint) RunResult }
  class IManagePrograms { <<interface>> +list() +get(id) +save(id, title, source) +remove(id) }
  class IProgramRepository { <<interface>> +findAll() +findById(id) +save(program) +remove(id) }
  class ITextStorage { <<interface>> +keys() +read(key) +write(key, text) +remove(key) }
  class IResultWriter { <<interface>> +beginTable(names, kinds) +writeRow(cells) +endTable() +writeMessage(text) }
  class Program { id; title; source; revision; +revise(title, source, now) }
  ICompileProgram <|.. CompileProgram
  IRunProgram <|.. RunProgram
  IManagePrograms <|.. ManagePrograms
  IProgramRepository <|.. MemoryProgramRepository
  IProgramRepository <|.. StorageProgramRepository
  ITextStorage <|.. FileStorage
  IResultWriter <|.. ResultCollector
  IResultWriter <|.. TableWriter
  IResultWriter <|.. CsvWriter
  ManagePrograms --> IProgramRepository
  StorageProgramRepository --> ITextStorage
  RunProgram --> IResultWriter
  IProgramRepository --> Program
```

## Running a program over HTTP

```mermaid
sequenceDiagram
  participant Browser
  participant Guard
  participant Executor
  participant RunProgram
  participant Engine
  Browser->>Guard: POST /ui/run
  Guard->>Guard: check origin and token
  Guard->>Executor: run(source)
  Executor->>Executor: check concurrent runs
  Executor->>RunProgram: run(source, collector, limits, checkpoint)
  RunProgram->>RunProgram: compile
  RunProgram->>Engine: run()
  loop at least every 16,384 steps
    Engine->>Executor: checkpoint()
    Note right of Executor: abort after the deadline,<br>let other requests run
  end
  Engine-->>RunProgram: status or error
  RunProgram-->>Executor: RunResult
  Executor-->>Browser: HTML fragment
```
