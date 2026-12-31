---
title: Agentica 0.52.0
description: Agentica 0.52.0 compiles only what an edit changes, runs the compiler with the JIT, and makes a last if with an else give the value of its block everywhere.
date: 2026-12-31T09:41:10Z
draft: false
tags: [release]
---

Agentica 0.52.0 is out. After an edit, your program and its tests start sooner, because only what changed is compiled. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.52.0/CHANGELOG.md#0520---2026-12-31), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.52.0).

There are two [breaking changes](#breaking-changes). Most programs need no edit: in our own repository only one test program did.

## What is new

### Only what you edit is compiled

`agentica FILE.agc`, `agentica compile` and `agentica test` now keep the compiled form of each file in `_build/bytecode/`. After an edit they compile the files that the edit changes and take the others from there. A project of 140 files is ready in less than half the time.

- The first compile takes about a quarter longer, because it writes those files. In a CI job that compiles once, use `--no-cache`.
- An edit that changes what every file sees, such as a new function in a file that all import, can still compile almost everything.
- `agentica build --exe` always compiles the whole program.

The [command line page](https://agentica-lang.github.io/agentica/cli/#bytecode-cache) has the details.

### A faster compiler

The compiler of Agentica is written in Agentica, and the JIT now runs it too. Compiling a large program is about a fifth faster. `--jit off` turns it off there as well.

`agentica check` also answers much sooner when a module that many files import has an error, because it no longer looks for the same error again in each of those files.

### Lint suggestions for editors

`Analysis.lint(session, path)` in `std/analysis` gives the suggestions of `agentica lint`, also for the text of a buffer that is not saved yet.

## Breaking changes

### A last `if` gives the value of its block

A last `if` with an `else` now gives the value of its block everywhere, as a last `case` does. Before, it gave nothing in some blocks, such as that of `Task.spawn`. This works now:

```agentica
def grade(score: Int) -> String
  "score #{score}"
end

def main() -> Void
  task = Task.spawn do
    if System.args.empty?
      grade(7)
    else
      grade(9)
    end
  end

  puts(Task.await(task))
end
```

```output
score 7
```

A task that should give nothing, but ends with an `if` that gives a value in every branch, stops compiling:

```agentica
def compute() -> Int = 5

def main() -> Void
  task: Task[Void] = Task.spawn do
    if System.args.empty?
      compute()
    else
      compute()
    end
  end

  Task.await(task)
end
```

`agentica check` says "expected Task[Void], found Task[Int]". To give nothing, end a branch with `_ = compute()`. In this program, that one change is enough.

Two branches of different types are now an error too, unless one of them gives nothing.

### Structs of files that are not imported

A block such as `->(p) { p.width }` takes the type of `p` from the field that it reads. It now looks only in the files that its own file imports, directly or through others. If the struct is elsewhere in the program, `agentica check` says that the type of the parameter is not known. Import the file of the struct and write the type: `->(p: Pens.Pen) { p.width }`.

## Also

- On macOS, a program with a window no longer loses a signal, such as Ctrl-C, that comes right after another one.
- `std/analysis` answers from the buffer also when a question spells the path of the file in another way.
- A large table of constants of an enum with many cases is checked faster.
