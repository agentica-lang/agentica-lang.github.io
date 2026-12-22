---
title: Agentica 0.48.0
description: Agentica 0.48.0 makes agentica check over a folder much faster, adds --max-depth for deep recursion, and applies --max-heap to tests.
date: 2026-12-22T18:29:50Z
draft: false
tags: [release]
---

Agentica 0.48.0 is out. Most of it is about `agentica check`, which now answers in under a second on a large project when nothing changed. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.48.0/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.48.0).

There are no breaking changes in the language or the library. One change can stop a script: `--flush-timeout`, `--dump` and `--dump-ir` in front of `test` did nothing, and are now an error.

## What is new

### A faster `agentica check`

`agentica check` over a folder used to check each file as a program of its own, so a module that 100 files import was linked 100 times. Two things changed:

- The files of a project are checked together, and a module that they share is checked once.
- `check` remembers each file that passed. While its text, everything it imports, the manifest, the lock and the packages are the same, the next run answers after reading the files.

```sh
agentica check .
```

These are the times on a generated project of 140 files and 100,000 lines, on a 4-core laptop-class x86 CPU. They were measured while the changes were developed, with one or two runs each, so read them as sizes:

| | 0.47.1 | 0.48.0 |
|---|---|---|
| Nothing changed | 20 s | 0.3 s |
| After an edit of a module that many files import | about 60 s | about 10 s |
| Empty cache | 29 s | about 14 s |

The answers do not change: a file with a problem gives the same diagnostic as when it is checked alone. The cost is memory. With an empty cache, that project takes about 630 MB, against 490 MB before. With nothing changed it takes 93 MB, about half of what it took.

One case is still slow. A type error in a module that most files import makes `check` look at each of those files alone.

### Deeper recursion with `--max-depth`

Calls nest at most 10,000 deep in a task. This program goes to 50,000:

```agentica
def depth(n: Int) -> Int
  return 0 if n == 0

  1 + depth(n - 1)
end

def main() -> Void
  puts(depth(50_000))
end
```

Without the flag it stops with `RUNTIME-STACK-OVERFLOW`. With it, the program runs:

```sh
agentica --max-depth 60000 depth.agc
```

```output
50000
```

The limit goes from 1 to 1,000,000. `agentica run`, `agentica test` and `agentica repl` take the flag too. A tail call does not count toward the limit, so it is still the better choice when the recursion can be written that way.

A task deep in a recursion that allocates also runs faster: almost 5 times at 900,000 nested calls. It can hold more memory while it does.

### `agentica test` applies `--max-heap`

The flag was accepted in front of `test` and then ignored. Now it works before or after `test`, and it limits each test file, the step program and the programs under test. Here, one test file makes a list of 400 MB:

```sh
agentica --seed 1 test --max-heap 64M
```

```output
FAIL /tmp/demo/test/big_test.agc / a list of big texts
/tmp/demo/test/big_test.agc:1:1 [RUNTIME-HEAP-LIMIT] the program needs more memory than --max-heap allows
PASS /tmp/demo/test/small_test.agc / a sum
1 passed, 1 failed, 0 skipped, 0 not executed, 0 file errors, seed 1
```

The other test files still run.
