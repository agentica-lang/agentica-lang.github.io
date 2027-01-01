---
title: Agentica 0.53.0
description: Agentica 0.53.0 puts the machine code of marked functions inside the files of build --exe, finds the functions worth a mark, and checks large projects faster.
date: 2027-01-01T08:45:39Z
draft: false
tags: [release]
---

Agentica 0.53.0 is out. A program built as one file can now carry machine code for its heavy functions, so it runs them at full speed on a computer that has no C compiler. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.53.0/CHANGELOG.md#0530---2027-01-01), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.53.0).

There are no breaking changes.

## What is new

### Machine code inside a built file

`@Native(pure)` marks a function that Agentica compiles to C. Until now, `agentica build --exe` left that code out, and the built file ran the function as bytecode. Now the machine code goes in the file.

This program looks for the longest Collatz sequence that starts below a million:

```agentica
@Native(pure)
def steps(start: Int) -> Int
  n = start
  count = 0
  while n != 1
    if n % 2 == 0
      n = n / 2
    else
      n = 3 * n + 1
    end

    count += 1
  end

  count
end

def main() -> Void
  best = 0
  for n in 1..1_000_000
    best = [best, steps(n)].max.unwrap!
  end

  puts(best)
end
```

```output
524
```

```sh
agentica build --exe collatz.agc -o collatz
./collatz
```

On a 4-core x86 laptop-class CPU, the built file takes 0.8 to 0.9 s with the mark and about 2.8 s without it.

- You need a C compiler to build the file, not to run it. Nothing is written to the disk of the computer that runs it.
- The code runs on any 64-bit processor of the same kind, not only on a processor like yours.
- When the file can only have bytecode, the warning `BUILD-AOT` says why. The results are the same.

The [command line page](https://agentica-lang.github.io/agentica/cli/#compiled-functions) has the details.

### Find the functions worth a mark

`agentica lint --aot` reads your project and lists the functions that can take the mark and have a loop or a recursion. This is what it says for the program above, without its mark:

```text
collatz.agc:1:1 LINT-AOT-FITS steps fits @Native(pure): mark it, measure, and keep the mark if it pays
lint: 1 suggestion in 1 of 1 file
```

It also lists the functions that nearly fit, with the one reason against the mark. A mark does not always make a function faster, so measure before you keep it.

### Faster edits and checks

- After an edit, a program with marked functions compiles only what the edit changes, as any other program does. The C compiler seldom starts when no marked function changed.
- `agentica check` no longer slows down when you break a declaration that many files import. In a project of 339 files it went from 84 s to 18 s.

## Also

- `agentica lint` and `Analysis.lint` look inside `module` blocks, and no longer suggest an import by name that does not check.
- On Windows, windows and dialogs are no longer stretched on a scaled screen. A program that draws its own windows and does not handle DPI now shows them small instead of blurry.
- With a `CC` whose options need a library of the compiler, such as `--coverage`, marked functions run as bytecode, with a notice.
