# NAF v4 description

## Concepts

| View | Content |
|---|---|
| **C1 Capability taxonomy** | Check COBOL programs; run COBOL programs safely; manage stored programs; observe the service |
| **C2 Enterprise vision** | One compiler core, used as a library, on the command line and as a service |

## Service specifications

| Service (S1, S3) | Interface | Consumers |
|---|---|---|
| Compile | `POST /api/v1/compile`, `/ui/compile`, `uim-cobol check`, `uim-cobol disasm`, `ICompileProgram` | Developers, tools |
| Run | `POST /api/v1/run`, `POST /api/v1/programs/:id/run`, `/ui/run`, `uim-cobol run`, `IRunProgram` | Developers, tools |
| Program management | `/api/v1/programs`, `/programs`, `uim-cobol list/show/save/delete`, `IManagePrograms` | Developers |
| Monitoring | `/health`, `/metrics`, `/status` | Operations |

## Logical specifications

| View | Content |
|---|---|
| **L2 Logical scenario** | Client → guard → use case → compiler → virtual machine → result |
| **L4 Logical activities** | Tokenize, parse, lay out the storage, check and generate, execute with checkpoints |
| **L7 Information model** | Program (id*, title, source, revision, createdAt, updatedAt); Diagnostic (severity, line, column, message); RunResult (status, output, error, errorLine, steps, milliseconds) |
| **L8 Logical constraints** | Ids match `[a-z0-9][a-z0-9_-]{0,63}`; source is valid UTF-8 up to 256 KiB; every run has limits for steps, time, output, storage, texts and call depth |

## Physical resource specifications

| View | Content |
|---|---|
| **P1 Resource types** | Library `uim-compilers-cobol`; executables `uim-cobol` and `uim-cobol-server` |
| **P2 Resource structure** | One process with an event loop. Pages and assets are compiled into the binary |
| **P3 Resource connectivity** | HTTP or HTTPS, default `127.0.0.1:8080`; no outgoing connections |
| **P7 Data model** | One JSON file per program in `data/programs`, or in memory only |

## Security

| Topic | Measure |
|---|---|
| Access | JWT (HS256) as bearer token or HttpOnly cookie; no public address without a secret unless explicitly allowed |
| Untrusted programs | No access to files, network or processes; limited resources; bounded nesting in the parser |
| D functions | Programs can only call registered `@safe` or `@trusted` functions. These run without limits, so a public service must only offer harmless and fast ones |
| Browser | Content-Security-Policy for the own origin only, origin check for changing requests, escaped output |
| Limitations | All valid tokens have the same rights; single tokens cannot be revoked; there is no rate limit per user |
