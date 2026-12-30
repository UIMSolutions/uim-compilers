module uim.compilers.python.infrastructure.tests.security;

version (unittest):

import core.time : hours, minutes;
import std.array : replicate, replace;
import std.datetime : DateTime, SysTime, UTC;
import std.exception : assertThrown;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.infrastructure;
import uim.compilers.python.ports;

private final class FixedClock : IClock {
  SysTime time;

  @safe SysTime now() {
    return time;
  }
}

unittest {
  auto clock = new FixedClock;
  clock.time = SysTime(DateTime(2026, 1, 1), UTC());
  auto jwt = new JwtAuthenticator("s".replicate(32), clock);
  const token = jwt.issue("ann", 1.hours);
  assert(jwt.verify(token) == "ann");
  assert(jwt.verify(token[0 .. $ - 1]) is null);
  assert(jwt.verify("x" ~ token) is null);
  assert(new JwtAuthenticator("t".replicate(32), clock).verify(token) is null);
  foreach (bad; ["", ".", "..", "a.b.c", "eyJhbGciOiJub25lIn0.eyJzdWIiOiJhIn0."]) {
    assert(jwt.verify(bad) is null, bad);
  }
  clock.time += 61.minutes;
  assert(jwt.verify(token) is null, "expired");
  assertThrown!ValidationException(new JwtAuthenticator("short", clock));
}

version (PythonApp) unittest {
  import std.file : remove, tempDir, write;
  import std.path : buildPath;
  import std.uuid : randomUUID;

  const base = buildPath(tempDir, "uim-python-" ~ randomUUID.toString);
  scope (exit) {
    remove(base ~ ".yaml");
    remove(base ~ ".json");
  }
  write(base ~ ".yaml", "server:\n  port: 9000\nstorage:\n  type: memory\n");
  write(base ~ ".json", `{"server": {"port": 9001}, "security": {"allowAnonymous": true}}`);

  const fromYaml = loadSettings(base ~ ".yaml", ["PYTHON_LOG_LEVEL": "warn"]);
  assert(fromYaml.port == 9000 && fromYaml.storage == StorageKind.memory && fromYaml.logLevel == "warn");
  assert(loadSettings(base ~ ".yaml", ["PYTHON_PORT": "9002"]).port == 9002);
  const fromJson = loadSettings(base ~ ".json", null);
  assert(fromJson.port == 9001 && fromJson.allowAnonymous);

  assertThrown!ValidationException(loadSettings(base ~ ".missing", null));
  assertThrown!ValidationException(loadSettings(base ~ ".yaml", ["PYTHON_PORT": "x"]));
  assertThrown!ValidationException(loadSettings(base ~ ".yaml", ["PYTHON_HOST": "0.0.0.0"]));
  assertThrown!ValidationException(loadSettings(base ~ ".yaml", ["PYTHON_TLS_KEY": "key.pem"]));
}
