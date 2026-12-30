module uim.compilers.python.infrastructure.configuration.settings;

import std.algorithm : canFind;
import std.conv : ConvException, to;
import std.exception : enforce;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.types.limits;

@safe:

enum StorageKind {
  memory,
  filesystem
}

/// Typed configuration of the applications. The initial values are the defaults.
struct Settings {
  string host = "127.0.0.1";
  ushort port = 8080;
  string tlsCertificate;
  string tlsKey;

  string jwtSecret;          /// Empty disables authentication
  bool allowAnonymous;       /// Permit a public address without authentication

  StorageKind storage = StorageKind.filesystem;
  string storagePath = "data/programs";

  ExecutionLimits limits;
  uint maxSeconds = 10;      /// Wall-clock time of one run
  uint maxConcurrentRuns = 8;

  string logLevel = "info";

  bool usesTls() const {
    return tlsCertificate.length > 0;
  }

  /// Assign a value by its name in the configuration file.
  void set(string key, string value) {
    try {
      switch (key) {
        case "server.host": host = value; break;
        case "server.port": port = value.to!ushort; break;
        case "server.tlsCertificate": tlsCertificate = value; break;
        case "server.tlsKey": tlsKey = value; break;
        case "security.jwtSecret": jwtSecret = value; break;
        case "security.allowAnonymous": allowAnonymous = value.to!bool; break;
        case "storage.type": storage = value.to!StorageKind; break;
        case "storage.path": storagePath = value; break;
        case "limits.steps": limits.maxSteps = value.to!ulong; break;
        case "limits.outputBytes": limits.maxOutputBytes = value.to!size_t; break;
        case "limits.cells": limits.maxCells = value.to!size_t; break;
        case "limits.seconds": maxSeconds = value.to!uint; break;
        case "limits.concurrentRuns": maxConcurrentRuns = value.to!uint; break;
        case "logging.level": logLevel = value; break;
        default: throw new ValidationException("Unknown setting " ~ key);
      }
    } catch (ConvException) {
      // The value may be a secret, so it is not repeated here.
      throw new ValidationException("Invalid value for the setting " ~ key);
    }
  }

  /// Check rules that involve several settings.
  void validate() const {
    enforce!ValidationException((tlsCertificate.length > 0) == (tlsKey.length > 0),
      "server.tlsCertificate and server.tlsKey have to be set together");
    enforce!ValidationException(["debug", "info", "warn", "error"].canFind(logLevel),
      "logging.level has to be debug, info, warn or error");
    enforce!ValidationException(maxSeconds > 0 && maxConcurrentRuns > 0 && limits.maxSteps > 0,
      "The limits have to be positive");
    enforce!ValidationException(jwtSecret.length || allowAnonymous || ["127.0.0.1", "::1", "localhost"].canFind(host),
      "Refusing to listen on " ~ host ~ " without authentication. Set PYTHON_JWT_SECRET, "
        ~ "or PYTHON_ALLOW_ANONYMOUS=true if this is intended");
  }
}

/// Environment variables and the settings they override.
immutable string[2][] environmentVariables = [
  ["PYTHON_HOST", "server.host"],
  ["PYTHON_PORT", "server.port"],
  ["PYTHON_TLS_CERTIFICATE", "server.tlsCertificate"],
  ["PYTHON_TLS_KEY", "server.tlsKey"],
  ["PYTHON_JWT_SECRET", "security.jwtSecret"],
  ["PYTHON_ALLOW_ANONYMOUS", "security.allowAnonymous"],
  ["PYTHON_STORAGE", "storage.type"],
  ["PYTHON_STORAGE_PATH", "storage.path"],
  ["PYTHON_LIMIT_STEPS", "limits.steps"],
  ["PYTHON_LIMIT_OUTPUT_BYTES", "limits.outputBytes"],
  ["PYTHON_LIMIT_CELLS", "limits.cells"],
  ["PYTHON_LIMIT_SECONDS", "limits.seconds"],
  ["PYTHON_LIMIT_CONCURRENT_RUNS", "limits.concurrentRuns"],
  ["PYTHON_LOG_LEVEL", "logging.level"]
];
