# NAF v4 description

## Concepts

| View | Content |
|---|---|
| **C1 Capability taxonomy** | Check SQL scripts; run SQL scripts safely; manage stored scripts; observe the service |
| **C2 Enterprise vision** | One compiler core, used as a library, on the command line and as a service |

## Service specifications

| Service (S1, S3) | Interface | Consumers |
|---|---|---|
| Compile | `POST /api/v1/compile`, `/ui/compile`, `uim-sql check`, `uim-sql plan`, `ICompileProgram` | Developers, tools |
| Run | `POST /api/v1/run`, `POST /api/v1/programs/:id/run`, `/ui/run`, `uim-sql run`, `IRunProgram` | Developers, tools |
| Program management | `/api/v1/programs`, `/programs`, `uim-sql list/show/save/delete`, `IManagePrograms` | Developers |
| Monitoring | `/health`, `/metrics`, `/status` | Operations |

## Logical specifications

| View | Content |
|---|---|
| **L2 Logical scenario** | Client → guard → use case → compiler → engine → results |
| **L4 Logical activities** | Tokenize, parse, bind, plan, execute with checkpoints |
| **L7 Information model** | Program (id*, title, source, revision, createdAt, updatedAt); Diagnostic (severity, line, column, message); RunResult (status, results, error, errorLine, steps, milliseconds); StatementResult (isTable, message, columns, rows) |
| **L8 Logical constraints** | Ids match `[a-z0-9][a-z0-9_-]{0,63}`; source is valid UTF-8 up to 256 KiB; compilation has a work limit; every run has limits for steps, time, results, memory and text length |

## Physical resource specifications

| View | Content |
|---|---|
| **P1 Resource types** | Library `uim-compilers-sql`; executables `uim-sql` and `uim-sql-server` |
| **P2 Resource structure** | One process with an event loop. Pages and assets are compiled into the binary |
| **P3 Resource connectivity** | HTTP or HTTPS, default `127.0.0.1:8080`; no outgoing connections |
| **P7 Data model** | One JSON file per program in `data/programs`, or in memory only |

## Security

| Topic | Measure |
|---|---|
| Access | JWT (HS256) as bearer token or HttpOnly cookie; no public address without a secret unless explicitly allowed |
| Untrusted scripts | No access to files, network or processes; a new database for every run; limited resources; bounded nesting in the parser |
| Browser | Content-Security-Policy for the own origin only, origin check for changing requests, escaped output |
| Limitations | All valid tokens have the same rights; single tokens cannot be revoked; there is no rate limit per user |
