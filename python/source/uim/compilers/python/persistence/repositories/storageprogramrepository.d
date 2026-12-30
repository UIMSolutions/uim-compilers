module uim.compilers.python.persistence.repositories.storageprogramrepository;

import std.algorithm : filter, sort;
import std.array : array;
import uim.compilers.python.domain.entities;
import uim.compilers.python.persistence.mappers;
import uim.compilers.python.ports.repositories;
import uim.compilers.python.ports.storages;

@safe:

/// Keeps every program as one JSON record in a text storage, such as a directory.
final class StorageProgramRepository : IProgramRepository {
  private ITextStorage _storage;

  this(ITextStorage storage) {
    _storage = storage;
  }

  Program[] findAll() {
    Program[] result;
    foreach (id; _storage.keys.filter!(key => Program.isValidId(key)).array.sort) {
      // The file may have been removed in the meantime
      if (auto program = findById(id)) {
        result ~= program;
      }
    }
    return result;
  }

  Program findById(string id) {
    string text;
    return _storage.read(id, text) ? recordFromJson(id, text).toEntity : null;
  }

  void save(Program program) {
    _storage.write(program.id, program.toRecord.toJson);
  }

  bool remove(string id) {
    return _storage.remove(id);
  }
}
