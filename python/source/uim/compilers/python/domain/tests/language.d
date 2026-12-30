module uim.compilers.python.domain.tests.language;

version (unittest):

import uim.compilers.python.domain;
import uim.compilers.python.domain.tests.runner;

@safe:

/// Evaluate an expression and compare its representation.
private void evaluates(string expression, string expected, size_t line = __LINE__) {
  check(run("print(repr((" ~ expression ~ ")))"), expected ~ "\n", line);
}

// All expected values are results of CPython 3.12. Numbers
unittest {
  evaluates("7 // -2, -7 % 3, 7 % -3, 7 / 2, -7.5 % 2, 2 ** -1", "(-4, 2, -2, 3.5, 0.5, 0.5)");
  evaluates("2 ** 100, -(1 << 70) >> 3, 9223372036854775807 + 1", "(1267650600228229401496703205376, -147573952589676412928, 9223372036854775808)");
  evaluates("-(1 << 70) | 5, (1 << 66) ^ -3, ~5", "(-1180591620717411303419, -73786976294838206467, -6)");
  evaluates("10 ** 30 / 7, 10 ** 30 // -7", "(1.4285714285714285e+29, -142857142857142857142857142858)");
  evaluates("0.1 + 0.2, 1e16, 1e-5, 5e-324, -0.0, 1e15", "(0.30000000000000004, 1e+16, 1e-05, 5e-324, -0.0, 1000000000000000.0)");
  evaluates("round(2.5), round(2.675, 2), round(35, -1), round(1234.5, -2)", "(2, 2.67, 40, 1200.0)");
  evaluates("2 ** 53 + 1 == float(2 ** 53), hash(1) == hash(1.0), True + 1", "(False, True, 2)");
  evaluates("divmod(-7, 2), pow(3, 200, 1000007), pow(3, -1, 7), int('-0x1f', 16)", "((-4, 1), 959082, 5, -31)");
  evaluates("sum([0.1] * 10), int(1e20), float('1_0.5e1')", "(1.0, 100000000000000000000, 105.0)");
  evaluates("-2 ** 2, 1 < 2 > 3, 0 or 'x', not 1 == 2", "(-4, False, 'x', True)");
}

// Strings
unittest {
  evaluates("'héllo'[::-1], 'héllo'[1:3], len('héllo'), 'ö' in 'wörld'", "('olléh', 'él', 5, True)");
  evaluates("' a b '.split(), 'a,,b'.split(','), 'a-b-c'.rsplit('-', 1)", "(['a', 'b'], ['a', '', 'b'], ['a-b', 'c'])");
  evaluates("'abcd'.center(7, '-'), '-42'.zfill(5), 'aXbX'.replace('X', '', 1)", "('--abcd-', '-0042', 'abX')");
  evaluates("'it\\'s', 'a\\n\\\\', '\\x01'", "(\"it's\", 'a\\n\\\\', '\\x01')");
  evaluates("f'{3.14159:.2f}|{42:05d}|{1234567:,}|{255:#x}|{0.5:.0%}|{\"a\":^5}|{1+1=}|{\"q\"!r:>5}'",
    "\"3.14|00042|1,234,567|0xff|50%|  a  |1+1=2|  'q'\"");
  evaluates("f'{12.0:.3} {123.0:.3} {1234.5:010,.1f} {{}} {1:{\"<\"}{3}}'", "'12.0 1.23e+02 0,001,234.5 {} 1  '");
  evaluates("'%d %5.1f %-3s| %r %%' % (1, 2.25, 'a', 'b')", "\"1   2.2 a  | 'b' %\"");
  evaluates("'{0:>3} {name!r} {1[0]}'.format(1, [2], name='n')", "\"  1 'n' 2\"");
}

// Containers
unittest {
  evaluates("[*range(3), *'ab'], (*[1], 2), {**{'a': 1}, 'b': 2}", "([0, 1, 2, 'a', 'b'], (1, 2), {'a': 1, 'b': 2})");
  evaluates("[(i, j) for i in range(3) if i for j in range(i)]", "[(1, 0), (2, 0), (2, 1)]");
  evaluates("range(0, 10, 3)[::-1], range(10)[2:8:2], 7 in range(9, 0, -2), len(range(0, 10, 3))", "(range(9, -3, -3), range(2, 8, 2), True, 4)");
  evaluates("{1, 2, 3} & {2, 3}, {1} <= {1, 2}, {1, 2} == frozenset([2, 1])", "({2, 3}, True, True)");
  evaluates("sorted('bca', reverse=True), sorted([(1, 'b'), (0, 'b'), (2, 'a')], key=lambda t: t[1])",
    "(['c', 'b', 'a'], [(2, 'a'), (1, 'b'), (0, 'b')])");
  evaluates("list(zip([1, 2], 'ab')), list(enumerate('a', 1)), max('abc', key=lambda c: -ord(c))",
    "([(1, 'a'), (2, 'b')], [(1, 'a')], 'a')");
  check(run("a = [1, 2, 3, 4]\na[1:3] = [9]\ndel a[0]\na[0] += 1\nprint(a)"), "[10, 4]\n");
  check(run("a, (b, *c) = 1, [2, 3, 4]\nprint(a, b, c)"), "1 2 [3, 4]\n");
  check(run("d = {}\nd['s'] = d\nprint(d)\na = []\na.append(a)\nprint(a)"), "{'s': {...}}\n[[...]]\n");
}

// Functions
unittest {
  check(run("def f(a, /, b=2, *c, d, **e): return a, b, c, d, e\nprint(f(1, d=4), f(1, 2, 3, d=4, x=5), f(*[1, 2], **{'d': 3}))"),
    "(1, 2, (), 4, {}) (1, 2, (3,), 4, {'x': 5}) (1, 2, (), 3, {})\n");
  check(run("def f():\n  n = 0\n  def g():\n    nonlocal n\n    n += 1\n    return n\n  return g\ng = f()\ng()\nprint(g())"), "2\n");
  check(run("print([f() for f in [lambda: i for i in range(3)]], [f() for f in [lambda i=i: i for i in range(3)]])"),
    "[2, 2, 2] [0, 1, 2]\n");
  check(run("def g():\n  try:\n    x = yield 1\n    print(x)\n    yield 2\n  finally: print('end')\nh = g()\nprint(next(h), h.send('s'))\nh.close()"),
    "s\n1 2\nend\n");
  check(run("def a():\n  yield 1\n  return 2\ndef b():\n  r = yield from a()\n  yield r\nprint(list(b()))"), "[1, 2]\n");
}

// Classes
unittest {
  check(run("class A:\n  def f(self): return 'A'\nclass B(A):\n  def f(self): return 'B' + super().f()\n"
      ~ "class C(A):\n  def f(self): return 'C' + super().f()\nclass D(B, C): pass\nprint(D().f())"), "BCA\n");
  check(run("class P:\n  def __init__(self): self._x = 1\n  @property\n  def x(self): return self._x\n"
      ~ "  @x.setter\n  def x(self, v): self._x = v * 2\np = P()\np.x = 5\nprint(p.x, p.__dict__)"), "10 {'_x': 10}\n");
  check(run("class V:\n  def __init__(self, x): self.x = x\n  def __radd__(self, o): return V(self.x + o)\n"
      ~ "  def __eq__(self, o): return self.x == o.x\n  def __repr__(self): return f'V({self.x})'\n"
      ~ "print(sum([V(1)]), V(1) == V(1), V(1) != V(1))"), "V(1) True False\n");
  check(run("x = 1\nclass K:\n  x = x + 1\n  y = [x for _ in range(2)]\nprint(K.x, K.y)"), "2 [1, 1]\n");
}

// Exceptions and cleanup
unittest {
  check(run("def f():\n  for i in range(4):\n    try:\n      if i == 1: continue\n      if i == 2: return i\n      print('body')\n"
      ~ "    finally: print('cleanup', i)\nprint(f())"), "body\ncleanup 0\ncleanup 1\ncleanup 2\n2\n");
  check(run("def f():\n  while True:\n    try: return 1\n    finally: break\n  return 2\nprint(f())"), "2\n");
  check(run("try:\n  try: 1 / 0\n  except ArithmeticError as e:\n    print(repr(e))\n    raise\nexcept Exception as e: print('again', e)"),
    "ZeroDivisionError('division by zero')\nagain division by zero\n");
  check(run("class C:\n  def __enter__(self): return 1\n  def __exit__(self, t, e, b):\n    print(t, e)\n    return True\n"
      ~ "with C() as c: raise ValueError(c)\nprint('after')"), "<class 'ValueError'> 1\nafter\n");
  check(run("import sys\ntry: sys.exit()\nfinally: print('end')\nprint('never')"), "end\n");
}

// Source text
unittest {
  check(run("if 1:\r\n\tprint('a')\r\n\r\nprint('b')"), "a\nb\n");
  check(run("print(1,\n  2)  # comment\nx = 1; print(x)\nprint('a' 'b' \\\n  'c')"), "1 2\n1\nabc\n");
  check(run("print(input('? ') + input())", ["a", "b"]), "? ab\n");
  assert(compilePython("").succeeded && compilePython("# only a comment").succeeded);
}
