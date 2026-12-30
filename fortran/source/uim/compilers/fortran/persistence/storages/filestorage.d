module uim.compilers.fortran.persistence.storages.filestorage;

import std.exception : enforce;
import std.file : dirEntries, exists, mkdirRecurse, readText, removeFile = remove, rename, SpanMode, write;
import std.path : baseName, buildPath;
import std.string : endsWith;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.ports.storages;

@safe:

/// Stores texts as files in one directory.
final class FileStorage : ITextStorage {
  private string _directory;
  private string _extension;

  this(string directory, string extension) {
    _directory = directory;
    _extension = extension;
  }

  string[] keys() {
    if (!_directory.exists) {
      return null;
    }
    return (() @trusted {
      string[] result;
      foreach (entry; dirEntries(_directory, SpanMode.shallow)) {
        const name = entry.name.baseName;
        if (entry.isFile && name.endsWith(_extension)) {
          result ~= name[0 .. $ - _extension.length];
        }
      }
      return result;
    })();
  }

  bool read(string key, out string text) {
    const path = pathOf(key);
    if (!path.exists) {
      return false;
    }
    text = readText(path);
    return true;
  }

  /// Written to a temporary file first, so that a crash never leaves half a file.
  void write(string key, string text) {
    import std.process : thisProcessID;
    import std.conv : to;

    const path = pathOf(key);
    mkdirRecurse(_directory);
    const temporary = path ~ "." ~ thisProcessID.to!string ~ ".tmp";
    .write(temporary, text);
    rename(temporary, path);
  }

  bool remove(string key) {
    const path = pathOf(key);
    if (!path.exists) {
      return false;
    }
    removeFile(path);
    return true;
  }

  /// Second line of defense, the entity already restricts its ids.
  private string pathOf(string key) const {
    import std.string : indexOfAny;

    enforce!FortranException(key.length && key[0] != '.' && key.indexOfAny("/\\\0") < 0, "Invalid storage key");
    return buildPath(_directory, key ~ _extension);
  }
}
