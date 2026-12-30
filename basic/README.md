# UIM BASIC

A BASIC compiler written in D. It translates BASIC source text into bytecode and
runs it in a sandboxed virtual machine. You can use it as a library, on the
command line, or as a web service with a REST API and a playground.

## Quick start

```bash
dub run --config=cli -- run data/examples/primes.bas   # command line
dub run --config=server                                # http://127.0.0.1:8080
dub test                                               # all tests
```

As a library:

```d
import uim.compilers.basic;

auto console = new BufferedConsole("21");  // input lines
auto result = new RunProgram(new SystemClock)
  .run("INPUT a\nPRINT a * 2", console, ExecutionLimits.init);
assert(result.status == "completed");
assert(console.output == "? 21\n 42 \n");
```

The supported language is described in [docs/language.md](docs/language.md).

## Build configurations

| Configuration | Result | Dependencies |
|---|---|---|
| `default` (also `modules`, `tests`, `inits`, `calls`, `verbose`) | Library | none are compiled, but dub still resolves those of the applications |
| `cli` | `build/uim-basic` | uim-foundation:yaml |
| `server` | `build/uim-basic-server` | uim-foundation:yaml, vibe.d 0.10.7 |

## Command line

```
uim-basic run <file>         Run a program
uim-basic check <file>       Report errors and warnings
uim-basic disasm <file>      Show the compiled bytecode
uim-basic list | show <id> | save <id> <file> | delete <id>
uim-basic token <subject>    Create an access token for the server
```

The exit code is 0 on success, 1 for compile errors, 2 for runtime errors and 64
for anything else. `run` has no time or output limit unless you pass `--max-steps`.

## REST API

| Request | JSON body | Response |
|---|---|---|
| `POST /api/v1/compile` | `source` | `succeeded`, `diagnostics`, `listing` |
| `POST /api/v1/run` | `source`, `input`? | `status`, `output`, `error`, `errorLine`, `diagnostics`, `steps`, `milliseconds` |
| `GET /api/v1/programs` | | List of programs without source |
| `GET /api/v1/programs/:id` | | Program |
| `PUT /api/v1/programs/:id` | `source`, `title`? | Stored program |
| `DELETE /api/v1/programs/:id` | | |
| `POST /api/v1/programs/:id/run` | `input`? | Same as `run` |

```bash
curl http://127.0.0.1:8080/api/v1/run -H 'Content-Type: application/json' \
  -d '{"source": "PRINT 6 * 7"}'
```

A program that fails is still a successful request: check `status`, which is
`completed`, `stopped`, `compileError`, `runtimeError` or `limitExceeded`.

`GET /health` is public. `GET /metrics` returns counters in the Prometheus format.

## Configuration

Settings come from the built-in defaults, then `config/default.yaml` (or the YAML
or JSON file given with `--config`), then environment variables.

| Variable | Setting | Default |
|---|---|---|
| `BASIC_HOST`, `BASIC_PORT` | `server.host`, `server.port` | `127.0.0.1`, `8080` |
| `BASIC_TLS_CERTIFICATE`, `BASIC_TLS_KEY` | `server.tlsCertificate`, `server.tlsKey` | HTTP only |
| `BASIC_JWT_SECRET` | `security.jwtSecret` | no authentication |
| `BASIC_ALLOW_ANONYMOUS` | `security.allowAnonymous` | `false` |
| `BASIC_STORAGE`, `BASIC_STORAGE_PATH` | `storage.type`, `storage.path` | `filesystem`, `data/programs` |
| `BASIC_LIMIT_STEPS`, `BASIC_LIMIT_SECONDS` | `limits.steps`, `limits.seconds` | 50,000,000, 10 |
| `BASIC_LIMIT_OUTPUT_BYTES`, `BASIC_LIMIT_CELLS` | `limits.outputBytes`, `limits.cells` | 1 MiB, 2,000,000 |
| `BASIC_LIMIT_CONCURRENT_RUNS` | `limits.concurrentRuns` | 8 |
| `BASIC_LOG_LEVEL` | `logging.level` | `info` |

### Authentication

Without a secret, the server only listens on a local address. To make it
reachable from other machines, set a secret of at least 32 characters and use HTTPS:

```bash
export BASIC_JWT_SECRET="$(openssl rand -hex 32)"
BASIC_HOST=0.0.0.0 BASIC_TLS_CERTIFICATE=cert.pem BASIC_TLS_KEY=key.pem build/uim-basic-server
build/uim-basic --hours 24 token ann
```

API clients send the token as `Authorization: Bearer <token>`. In the browser,
paste it on the sign-in page. All valid tokens have the same rights, and a token
stays valid until it expires or the secret changes.

## Architecture

The dependencies point inwards: the domain knows nothing about files, HTTP or vibe.d.

```
source/uim/compilers/basic/
  domain/          compiler and virtual machine, program entity
  application/     use cases, transport objects
  ports/           interfaces between the layers
  persistence/     in-memory and file repositories
  infrastructure/  configuration, JWT, metrics, clock
  presentation/    cli, http, rest, web
  container.d      connects ports and adapters
config/  data/examples/  docs/  tests/  views/
```

A program passes through these services in `domain/services`:

`lexer` → `parser` → `analyzer` (with `constantfolder`) → `codegenerator` → `virtualmachine`

The adapters for OData, webview, GTK, Fluid and Unix sockets of the architecture
template are not implemented. New ones belong into `presentation/` and use the
same ports.

See [uml.md](uml.md) for diagrams and [naf.md](naf.md) for the NAF v4 views.

## License

Apache-2.0. The web assets in `views/assets` have their own licenses.
