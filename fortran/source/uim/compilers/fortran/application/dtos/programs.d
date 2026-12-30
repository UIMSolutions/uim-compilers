module uim.compilers.fortran.application.dtos.programs;

import uim.compilers.fortran.domain.entities;

@safe:

/// Stored program without its source, used in lists.
struct ProgramSummary {
  string id;
  string title;
  uint revision;
  string updatedAt; /// ISO 8601, UTC

  this(const Program program) {
    id = program.id;
    title = program.title;
    revision = program.revision;
    updatedAt = program.updatedAt.toUTC.toISOExtString(0);
  }
}

/// Complete stored program.
struct ProgramDto {
  string id;
  string title;
  string source;
  uint revision;
  string createdAt; /// ISO 8601, UTC
  string updatedAt; /// ISO 8601, UTC

  this(const Program program) {
    id = program.id;
    title = program.title;
    source = program.source;
    revision = program.revision;
    createdAt = program.createdAt.toUTC.toISOExtString(0);
    updatedAt = program.updatedAt.toUTC.toISOExtString(0);
  }
}
