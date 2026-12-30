# UIM Java

A compiler for a large subset of Java 21, written in D. It translates source text
into bytecode and runs it in a sandboxed virtual machine. Neither a JDK nor a JVM is needed.
You can use it as a library, on the command line, or as a web service with a REST API and a playground.

## Quick start

```bash
dub run --config=cli -- run data/examples/Primes.java   # command line
dub run --config=server                                # http://127.0.0.1:8080
dub test                                               # all tests
```

As a library:

```d
import uim.compilers.java;

auto console = new BufferedConsole("21");  // input lines
auto result = new RunProgram(new SystemClock).run(`public class Twice {
  public static void main(String[] args) {
    System.out.print("? ");
    System.out.println(new java.util.Scanner(System.in).nextInt() * 2);
  }
}`, console, ExecutionLimits.init);
assert(result.status == "completed");
assert(console.output == "? 21\n42\n");
```

The supported language is described in [docs/language.md](docs/language.md).

## Build configurations

| Configuration | Result | Dependencies |
|---|---|---|
| `default` (also `modules`, `tests`, `inits`, `calls`, `verbose`) | Library | none are compiled, but dub still resolves those of the applications |
| `cli` | `build/uim-java` | uim-foundation:yaml |
| `server` | `build/uim-java-server` | uim-foundation:yaml, vibe.d 0.10.7 |

## Command line

```
uim-java run <file>         Run a program
uim-java check <file>       Report errors and warnings
uim-java disasm <file>      Show the compiled bytecode
uim-java list | show <id> | save <id> <file> | delete <id>
uim-java token <subject>    Create an access token for the server
```

The exit code is 0 on success, 1 for compile errors, 2 for runtime errors and 64
for anything else. `run` has no time or output limit unless you pass `--max-steps`.

Add `--build=release` to the `dub` commands for programs that calculate a lot.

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
  -d '{"source": "class A { public static void main(String[] args) { System.out.println(6 * 7); } }"}'
```

A program that fails is still a successful request: check `status`, which is
`completed`, `stopped`, `compileError`, `runtimeError` or `limitExceeded`.

`GET /health` is public. `GET /metrics` returns counters in the Prometheus format.

## Configuration

Settings come from the built-in defaults, then `config/default.yaml` (or the YAML
or JSON file given with `--config`), then environment variables.

| Variable | Setting | Default |
|---|---|---|
| `JAVA_HOST`, `JAVA_PORT` | `server.host`, `server.port` | `127.0.0.1`, `8080` |
| `JAVA_TLS_CERTIFICATE`, `JAVA_TLS_KEY` | `server.tlsCertificate`, `server.tlsKey` | HTTP only |
| `JAVA_JWT_SECRET` | `security.jwtSecret` | no authentication |
| `JAVA_ALLOW_ANONYMOUS` | `security.allowAnonymous` | `false` |
| `JAVA_STORAGE`, `JAVA_STORAGE_PATH` | `storage.type`, `storage.path` | `filesystem`, `data/programs` |
| `JAVA_LIMIT_STEPS`, `JAVA_LIMIT_SECONDS` | `limits.steps`, `limits.seconds` | 400,000,000, 10 |
| `JAVA_LIMIT_OUTPUT_BYTES`, `JAVA_LIMIT_CELLS` | `limits.outputBytes`, `limits.cells` | 1 MiB, 4,000,000 (one cell is 16 bytes) |
| `JAVA_LIMIT_CONCURRENT_RUNS` | `limits.concurrentRuns` | 8 |
| `JAVA_LOG_LEVEL` | `logging.level` | `info` |

### Authentication

Without a secret, the server only listens on a local address. To make it
reachable from other machines, set a secret of at least 32 characters and use HTTPS:

```bash
export JAVA_JWT_SECRET="$(openssl rand -hex 32)"
JAVA_HOST=0.0.0.0 JAVA_TLS_CERTIFICATE=cert.pem JAVA_TLS_KEY=key.pem build/uim-java-server
build/uim-java --hours 24 token ann
```

API clients send the token as `Authorization: Bearer <token>`. In the browser,
paste it on the sign-in page. All valid tokens have the same rights, and a token
stays valid until it expires or the secret changes.

## Architecture

The dependencies point inwards: the domain knows nothing about files, HTTP or vibe.d.

```
source/uim/compilers/java/
  domain/          compiler and virtual machine, program entity
  application/     use cases, transport objects
  ports/           interfaces between the layers
  persistence/     in-memory and file repositories
  infrastructure/  configuration, JWT, metrics, clock
  presentation/    cli, http, rest, web
  container.d      connects ports and adapters
library/           the Java library, written in Java, compiled into the binary
config/  data/examples/  docs/  tests/  views/
```

A program passes through these services in `domain/services`:

`lexer` → `parser` → `classtable` → `analyzer` → `flowanalyzer` → `codegenerator` → `virtualmachine`

`classtable` declares the classes and their members, `analyzer` checks the types with the rules
of `typesystem`, and `flowanalyzer` finds unreachable code and variables without a value.
Only those parts of the library are compiled that a program uses.

To add a class to the library, write it in `library/*.java`. Methods marked as `native` are
implemented in `natives` under the name `Class.method`. Operations on large values have to report
their costs with `charge` and `allocate`, otherwise programs could bypass their limits.

The adapters for OData, webview, GTK, Fluid and Unix sockets of the architecture
template are not implemented. New ones belong into `presentation/` and use the
same ports.

## Tests

`dub test` runs the tests of all layers, including a server on a local port. The programs in
`data/examples` and `tests/programs` are compared with `tests/expected`, which was written by
OpenJDK 21. To add one, create its expected output with the real Java:

```bash
java -Duser.language=en -Duser.country=US tests/programs/Name.java > tests/expected/Name.txt
```

Then increase the number of programs in `tests/examples_test.d`.

See [uml.md](uml.md) for diagrams and [naf.md](naf.md) for the NAF v4 views.

## License

Apache-2.0. The web assets in `views/assets` have their own licenses.
