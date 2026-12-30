module uim.compilers.python.domain.enumerations.valuekind;

/// Dynamic type of a runtime value.
enum ValueKind : ubyte {
  undefined, /// Unbound variable, never visible to programs
  none,
  notImplemented,
  ellipsis,
  boolean,
  integer,
  floating,
  bigInteger,
  text,
  tuple,
  list,
  dictionary,
  set,
  frozenSet,
  range,
  slice,
  view,
  iterator,
  function_,
  native,
  method,
  class_,
  instance,
  module_,
  property,
  staticMethod,
  classMethod,
  superProxy
}
