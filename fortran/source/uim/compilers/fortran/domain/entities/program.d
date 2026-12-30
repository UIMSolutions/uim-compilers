module uim.compilers.fortran.domain.entities.program;

import std.algorithm : all;
import std.ascii : isDigit, isLower;
import std.datetime : SysTime;
import std.string : strip;
import std.utf : validate, UTFException;
import uim.compilers.fortran.domain.exceptions;

@safe:

/// A stored Fortran program, identified by a short slug.
final class Program {
  enum maxIdLength = 64;
  enum maxTitleLength = 120;
  enum maxSourceBytes = 262_144;

  private string _id;
  private string _title;
  private string _source;
  private uint _revision;
  private SysTime _createdAt;
  private SysTime _updatedAt;

  /// Create a new program.
  this(string id, string title, string source, SysTime now) {
    this(id, title, source, 1, now, now);
  }

  /// Restore an existing program.
  this(string id, string title, string source, uint revision, SysTime createdAt, SysTime updatedAt) {
    if (!isValidId(id)) {
      throw new ValidationException(
        "The program id must have 1 to 64 characters: a-z, 0-9, '-' or '_', starting with a letter or digit");
    }
    _id = id;
    setContent(title, source);
    _revision = revision;
    _createdAt = createdAt;
    _updatedAt = updatedAt;
  }

  string id() const { return _id; }
  string title() const { return _title; }
  string source() const { return _source; }
  uint revision() const { return _revision; }
  SysTime createdAt() const { return _createdAt; }
  SysTime updatedAt() const { return _updatedAt; }

  /// Replace title and source, which starts a new revision.
  void revise(string title, string source, SysTime now) {
    setContent(title, source);
    _revision++;
    _updatedAt = now;
  }

  /// Ids are used as file names, so only a safe alphabet is allowed.
  static bool isValidId(string id) {
    return id.length > 0 && id.length <= maxIdLength && id[0] != '-' && id[0] != '_'
      && (() @trusted => cast(immutable(ubyte)[]) id)().all!(c => isLower(c) || isDigit(c) || c == '-' || c == '_');
  }

  private void setContent(string title, string source) {
    validateSource(source);
    title = title.strip;
    if (title.length > maxTitleLength) {
      throw new ValidationException("The program title is too long");
    }
    _title = title.length ? title : _id;
    _source = source;
  }

  /// Checks that apply to every source text, stored or not.
  static void validateSource(string source) {
    if (source.length > maxSourceBytes) {
      throw new ValidationException("The program source is larger than 256 KiB");
    }
    try {
      validate(source);
    } catch (UTFException) {
      throw new ValidationException("The program source is not valid UTF-8");
    }
  }
}

unittest {
  assert(Program.isValidId("hello-world_2"));
  foreach (id; ["", "../x", "A", "-a", "a.b", "a/b", "ä"]) {
    assert(!Program.isValidId(id), id);
  }
}
