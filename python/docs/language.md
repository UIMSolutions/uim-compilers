# Supported Python

A subset of Python 3.12. Programs behave like in CPython, except for the
differences below.

## Statements and expressions

| Topic | Supported |
|---|---|
| Statements | assignment with unpacking and `*rest`, augmented assignment, annotations (without effect), `if`, `while`, `for`, `else` of loops, `break`, `continue`, `pass`, `del`, `assert`, `global`, `nonlocal`, `import`, `from ... import` |
| Functions | default values, `*args`, `**kwargs`, keyword-only and positional-only parameters, closures, decorators, `lambda`, recursion |
| Generators | `yield`, `yield from`, `send`, `throw`, `close`, generator expressions |
| Classes | multiple inheritance, `super()`, properties, `staticmethod`, `classmethod`, operator overloading, `__getattr__`, `__setattr__`, `__call__`, `__format__` |
| Exceptions | `try`, `except`, `else`, `finally`, `raise ... from`, own exception classes, `with` |
| Expressions | all operators, chained comparisons, `:=`, conditional expressions, slices, comprehensions, f-strings including `{x!r:>{width}}` and `{x=}` |

## Types and functions

- Types: `int` (up to 65,536 bits), `float`, `bool`, `str`, `list`, `tuple`, `dict`, `set`, `frozenset`, `range`, `slice`
- Functions: `abs all any ascii bin callable chr delattr divmod enumerate exit filter format getattr hasattr hash hex id input isinstance issubclass iter len map max min next oct ord pow print quit repr reversed round setattr sorted sum super type vars zip`
- Modules: `math`, `random`, `time` (clocks only), `sys` (`argv`, `exit`, `maxsize`, `version`)

## Differences from CPython

- Sets keep the order of insertion, so they may be printed in a different order.
- `random` produces other numbers for the same seed.
- Some error messages have a different wording. The exception types are the same.
- Integers can have more than 4,300 decimal digits when they are converted to text.
- `yield from` does not pass on values given to `send` or exceptions given to `throw`.
- The variable of `except ... as name` is only deleted if the handler ends normally.
- `raise` without an exception only works directly inside of an `except` block.
- `super()` without arguments works in methods, but not in functions nested inside of them.
- Names such as `__secret` are not mangled in classes. `__new__`, `__del__`,
  `__slots__`, `__init_subclass__`, metaclasses and custom descriptors have no effect
  or are rejected.
- Classes can be derived from `object`, exceptions and own classes, but not from
  other built-in types.
- A list cannot be printed or compared if it is nested about 200 levels deep.

Not supported: files, `open`, `eval`, `exec`, `async`, `match`, `bytes`, `complex`,
exception groups, `import *`, `:=` in comprehensions, `print(file=...)`, docstrings
as `__doc__`, and all other modules.
