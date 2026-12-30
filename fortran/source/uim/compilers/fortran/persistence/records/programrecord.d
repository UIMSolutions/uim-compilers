module uim.compilers.fortran.persistence.records.programrecord;

/// Stored form of a program.
struct ProgramRecord {
  string id;
  string title;
  string source;
  uint revision;
  string createdAt; /// ISO 8601
  string updatedAt; /// ISO 8601
}
