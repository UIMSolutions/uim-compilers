# UIM SQL

A SQL compiler with its own database engine, written in D. It checks a script completely before
it runs, chooses indexes and join methods, and executes the script in a sandboxed in-memory database. No database
server is needed. You can use it as a library, on the command line, or as a web service with a REST API and a playground.

## Quick start

```bash
dub run --config=cli -- run data/examples/shop.sql   # command line
dub run --config=server                                # http://127.0.0.1:8080
dub test                                               # all tests
```

As a library:

```d
import uim.compilers.sql;

auto collector = new ResultCollector;
auto result = new RunProgram(new SystemClock)
  .run("SELECT 6 * 7 AS answer", collector, ExecutionLimits.init);
assert(result.status == "completed");
assert(collector.results[0].rows[0][0].get == "42");

// Only parse and format
auto diagnostics = new DiagnosticBag;
auto statements = parseSql("select a from t where a=1", diagnostics);
assert(toSql(statements[0]) == "SELECT a\nFROM t\nWHERE a = 1");
```

Every run starts with an empty database that is gone afterwards. The supported language is described in
[docs/language.md](docs/language.md).

## Build configurations

| Configuration | Result | Dependencies |
|---|---|---|
| `default` (also `modules`, `tests`, `inits`, `calls`, `verbose`) | Library | none are compiled, but dub still resolves those of the applications |
| `cli` | `build/uim-sql` | uim-foundation:yaml |
| `server` | `build/uim-sql-server` | uim-foundation:yaml, vibe.d 0.10.7 |

## Command line

```
uim-sql run <file>          Run a script (--csv prints the results as CSV)
uim-sql check <file>        Report errors and warnings
uim-sql plan <file>         Show how the statements are executed
uim-sql format <file>       Print the script in a uniform layout, without comments
uim-sql list | show <id> | save <id> <file> | delete <id>
uim-sql token <subject>     Create an access token for the server
```

Results go to standard output, messages such as `3 rows inserted` and errors to standard error.
The exit code is 0 on success, 1 for compile errors, 2 for runtime errors and 64
for anything else. `run` has no time or output limit unless you pass `--max-steps`.

Add `--build=release` to the `dub` commands for scripts with many rows.

## REST API

| Request | JSON body | Response |
|---|---|---|
| `POST /api/v1/compile` | `source` | `succeeded`, `diagnostics`, `listing` |
| `POST /api/v1/run` | `source` | `status`, `results`, `error`, `errorLine`, `diagnostics`, `steps`, `milliseconds` |
| `GET /api/v1/programs` | | List of programs without source |
| `GET /api/v1/programs/:id` | | Program |
| `PUT /api/v1/programs/:id` | `source`, `title`? | Stored program |
| `DELETE /api/v1/programs/:id` | | |
| `POST /api/v1/programs/:id/run` | | Same as `run` |

```bash
curl http://127.0.0.1:8080/api/v1/run -H 'Content-Type: application/json' \
  -d '{"source": "SELECT 6 * 7 AS answer"}'
```

`results` has one entry per statement: a `message`, or a table (`isTable`) with `columns` (`name`, `type`) and `rows`.
All values are text, and NULL is `null`.

A script that fails is still a successful request: check `status`, which is
`completed`, `compileError`, `runtimeError` or `limitExceeded`.

`GET /health` is public. `GET /metrics` returns counters in the Prometheus format.

## Configuration

Settings come from the built-in defaults, then `config/default.yaml` (or the YAML
or JSON file given with `--config`), then environment variables.

| Variable | Setting | Default |
|---|---|---|
| `SQL_HOST`, `SQL_PORT` | `server.host`, `server.port` | `127.0.0.1`, `8080` |
| `SQL_TLS_CERTIFICATE`, `SQL_TLS_KEY` | `server.tlsCertificate`, `server.tlsKey` | HTTP only |
| `SQL_JWT_SECRET` | `security.jwtSecret` | no authentication |
| `SQL_ALLOW_ANONYMOUS` | `security.allowAnonymous` | `false` |
| `SQL_STORAGE`, `SQL_STORAGE_PATH` | `storage.type`, `storage.path` | `filesystem`, `data/programs` |
| `SQL_LIMIT_STEPS`, `SQL_LIMIT_SECONDS` | `limits.steps`, `limits.seconds` | 50,000,000, 10 |
| `SQL_LIMIT_OUTPUT_BYTES`, `SQL_LIMIT_CELLS` | `limits.outputBytes`, `limits.cells` | 1 MiB, 2,000,000 (one cell is 32 bytes) |
| `SQL_LIMIT_CONCURRENT_RUNS` | `limits.concurrentRuns` | 8 |
| `SQL_LOG_LEVEL` | `logging.level` | `info` |

### Authentication

Without a secret, the server only listens on a local address. To make it
reachable from other machines, set a secret of at least 32 characters and use HTTPS:

```bash
export SQL_JWT_SECRET="$(openssl rand -hex 32)"
SQL_HOST=0.0.0.0 SQL_TLS_CERTIFICATE=cert.pem SQL_TLS_KEY=key.pem build/uim-sql-server
build/uim-sql --hours 24 token ann
```

API clients send the token as `Authorization: Bearer <token>`. In the browser,
paste it on the sign-in page. All valid tokens have the same rights, and a token
stays valid until it expires or the secret changes.

## Architecture

The dependencies point inwards: the domain knows nothing about files, HTTP or vibe.d.

```
source/uim/compilers/sql/
  domain/          compiler and database engine, program entity
  application/     use cases, transport objects
  ports/           interfaces between the layers
  persistence/     in-memory and file repositories
  infrastructure/  configuration, JWT, metrics, clock
  presentation/    cli, http, rest, web
  container.d      connects ports and adapters
config/  data/examples/  docs/  tests/  views/
```

A script passes through these services in `domain/services`:

`lexer` → `parser` → `statementbinder` (with `binder` and `catalog`) → `planner` → `engine`

- The binder resolves names and types. Scripts have no control flow, so it knows every table at every statement.
- The planner moves conditions to their tables, searches by index, and joins with loops or hash tables (`plans`).
- `storage` changes rows, checks constraints and undoes transactions; `table` has the rows and hash indexes.
- To add a function, extend the table in `functions`; for aggregate functions `aggregates`.

The adapters for OData, webview, GTK, Fluid and Unix sockets of the architecture
template are not implemented. New ones belong into `presentation/` and use the
same ports.

See [uml.md](uml.md) for diagrams and [naf.md](naf.md) for the NAF v4 views.

## License

Apache-2.0. The web assets in `views/assets` have their own licenses.
