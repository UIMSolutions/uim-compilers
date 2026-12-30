module uim.compilers.fortran.container;

import uim.compilers.fortran.application.usecases;
import uim.compilers.fortran.infrastructure;
import uim.compilers.fortran.persistence;
import uim.compilers.fortran.ports;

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

  this(Settings settings, IClock clock = new SystemClock) {
    this.settings = settings;
    this.clock = clock;
    compiler = new CompileProgram;
    runner = new RunProgram(clock);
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
