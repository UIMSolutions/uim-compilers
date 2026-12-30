module uim.compilers.cobol.container;

import uim.compilers.cobol.application.usecases;
import uim.compilers.cobol.extensions;
import uim.compilers.cobol.infrastructure;
import uim.compilers.cobol.persistence;
import uim.compilers.cobol.ports;

@safe:

/// Composition root: connects the ports with their adapters.
final class Container {
  Settings settings;
  IClock clock;
  ICompileProgram compiler;
  IRunProgram runner;
  IManagePrograms programs;
  Metrics metrics;
  JwtAuthenticator authenticator; /// null if authentication is disabled

  /// Params: library = D functions for the programs, null for the default ones
  this(Settings settings, IClock clock = new SystemClock, IFunctionLibrary library = null) {
    if (library is null) {
      library = defaultLibrary;
    }
    this.settings = settings;
    this.clock = clock;
    compiler = new CompileProgram(library);
    runner = new RunProgram(clock, library);
    programs = new ManagePrograms(createRepository(settings), clock);
    metrics = new Metrics;
    if (settings.jwtSecret.length) {
      authenticator = new JwtAuthenticator(settings.jwtSecret, clock);
    }
  }

  private static IProgramRepository createRepository(Settings settings) {
    final switch (settings.storage) {
      case StorageKind.memory:
        return new MemoryProgramRepository;
      case StorageKind.filesystem:
        return new StorageProgramRepository(new FileStorage(settings.storagePath, ".json"));
    }
  }
}
