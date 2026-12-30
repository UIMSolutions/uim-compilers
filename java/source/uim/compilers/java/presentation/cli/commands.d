module uim.compilers.java.presentation.cli.commands;

version (JavaApp):

import core.time : hours;
import std.exception : enforce;
import std.file : FileException, readText;
import std.getopt : config, defaultGetoptPrinter, getopt, GetOptException;
import std.process : environment;
import std.stdio : stderr, write, writefln, writeln;
import uim.compilers.java;
import uim.compilers.java.presentation.cli.terminal;

private enum ExitCode {
  success = 0,
  compileError = 1,
  runtimeError = 2,
  usage = 64
}

private enum usage = "Usage: uim-java [options] <command>

Commands:
  run <file>        Run a program
  check <file>      Report errors and warnings
  disasm <file>     Show the compiled bytecode
  dlang [class]     List the classes written in D, or the methods of one
  list              List the stored programs
  show <id>         Print a stored program
  save <id> <file>  Store a program
  delete <id>       Delete a stored program
  token <subject>   Create an access token for the server (needs JAVA_JWT_SECRET)

Options:";

/// Run the command line application. Returns the exit code of the process.
int runCommand(string[] arguments, DLibrary library = createPhobosLibrary) {
  string configuration;
  ulong maxSteps;
  uint tokenHours = 24;
  try {
    auto options = getopt(arguments, config.stopOnFirstNonOption,
      "config|c", "Configuration file (default: config/default.yaml)", &configuration,
      "max-steps", "Abort 'run' after this number of steps", &maxSteps,
      "hours", "Lifetime of the token (default: 24)", &tokenHours);
    if (options.helpWanted || arguments.length < 2) {
      defaultGetoptPrinter(usage, options.options);
      return options.helpWanted ? ExitCode.success : ExitCode.usage;
    }

    const command = arguments[1];
    const operands = arguments[2 .. $];
    void expect(size_t count) {
      enforce!GetOptException(operands.length == count, "Wrong number of arguments for '" ~ command ~ "'");
    }

    // Created on demand, 'run' and 'check' work without any configuration.
    Container container() {
      return new Container(loadSettings(configuration, environment.toAA));
    }

    switch (command) {
      case "run":
        expect(1);
        return runFile(operands[0], maxSteps, library);
      case "check":
        expect(1);
        return checkFile(operands[0], false, library);
      case "disasm":
        expect(1);
        return checkFile(operands[0], true, library);
      case "dlang":
        if (operands.length == 0) {
          writefln("%-(%s\n%)", library.classNames);
          return ExitCode.success;
        }
        expect(1);
        const signatures = library.signaturesOf(operands[0]);
        enforce!ValidationException(signatures.length, "Unknown class '" ~ operands[0] ~ "'");
        writefln("%-(%s\n%)", signatures);
        return ExitCode.success;
      case "list":
        expect(0);
        foreach (program; container.programs.list) {
          writefln("%-24s %4s  %s  %s", program.id, program.revision, program.updatedAt, program.title);
        }
        return ExitCode.success;
      case "show":
        expect(1);
        write(container.programs.get(operands[0]).source);
        return ExitCode.success;
      case "save":
        expect(2);
        container.programs.save(operands[0], null, readText(operands[1]));
        return ExitCode.success;
      case "delete":
        expect(1);
        container.programs.remove(operands[0]);
        return ExitCode.success;
      case "token":
        expect(1);
        auto authenticator = container.authenticator;
        enforce!ValidationException(authenticator !is null, "Set JAVA_JWT_SECRET to create tokens");
        writeln(authenticator.issue(operands[0], tokenHours.hours));
        return ExitCode.success;
      default:
        throw new GetOptException("Unknown command '" ~ command ~ "'");
    }
  } catch (GetOptException error) {
    stderr.writeln(error.msg, "\nTry 'uim-java --help'");
    return ExitCode.usage;
  } catch (JavaException error) {
    stderr.writeln("Error: ", error.msg);
  } catch (FileException error) {
    stderr.writeln("Error: ", error.msg);
  }
  return ExitCode.usage;
}

private int runFile(string file, ulong maxSteps, DLibrary library) {
  // Local programs are trusted with time and output, but not with all of the memory.
  ExecutionLimits limits;
  limits.maxSteps = maxSteps ? maxSteps : ulong.max;
  limits.maxOutputBytes = size_t.max;
  limits.maxTextLength = 100_000_000;
  limits.maxCells = 100_000_000;

  const result = new RunProgram(new SystemClock, library).run(readText(file), new TerminalConsole, limits);
  printDiagnostics(file, result.diagnostics);
  if (result.error.length) {
    stderr.writefln("%s:%s: runtime error: %s", file, result.errorLine, result.error);
    return ExitCode.runtimeError;
  }
  return result.status == "compileError" ? ExitCode.compileError : ExitCode.success;
}

private int checkFile(string file, bool withListing, DLibrary library) {
  const result = new CompileProgram(library).compile(readText(file));
  printDiagnostics(file, result.diagnostics);
  if (withListing) {
    write(result.listing);
  }
  return result.succeeded ? ExitCode.success : ExitCode.compileError;
}

private void printDiagnostics(string file, const DiagnosticDto[] diagnostics) {
  foreach (item; diagnostics) {
    stderr.writefln("%s:%s:%s: %s: %s", file, item.line, item.column, item.severity, item.message);
  }
}
