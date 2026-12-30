module uim.compilers.fortran.ports.storages.textstorage;

@safe:

/// Driven port: low-level store of named texts.
interface ITextStorage {
  string[] keys();
  bool read(string key, out string text);
  void write(string key, string text);
  bool remove(string key);
}
