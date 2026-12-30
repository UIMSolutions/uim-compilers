module uim.compilers.java.container;

import uim.compilers.java.application.usecases;
import uim.compilers.java.domain.services.dlibrary;
import uim.compilers.java.infrastructure;
import uim.compilers.java.persistence;
import uim.compilers.java.ports;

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

  /**
   * Params:
   *   library = D code that Java programs can use, or null
   */
  this(Settings settings, IClock clock = new SystemClock, DLibrary library = createPhobosLibrary) {
    if (library !is null) {
      library.validate();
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
