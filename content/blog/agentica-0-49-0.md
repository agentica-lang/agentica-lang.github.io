---
title: Agentica 0.49.0
description: Agentica 0.49.0 adds std/code to run Agentica code held as text, checks a project about 10 times faster after most edits, and runs tests in parallel by default.
date: 2026-12-23T16:42:04Z
draft: false
tags: [release]
---

Agentica 0.49.0 is out. A program can now run Agentica code that it holds as text, `agentica check` answers much faster after most edits, and `agentica test` runs files in parallel. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.49.0/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.49.0).

There are three breaking changes: `agentica repl` is gone, tests run in parallel, and `std/queue` has new types. They are [below](#breaking-changes).

## What is new

### Run code held as text

An agent or an MCP server often gets a piece of code from a model and has to run it. The new module `std/code` does that in a process of its own. A crash, an endless loop or a full heap in that code leaves your program running.

```agentica
import Code from "std/code"

def main() -> Void
  done = Code.run("def main() -> Void\n  puts(1)\n  puts(10 / 0)\nend\n").unwrap!
  puts(done.output)
  puts(done.problem.unwrap!.code)
end
```

```output
1

RUNTIME-DIVISION-BY-ZERO
```

By default the code gets 10 seconds, a heap of 256 MB and 1 MiB of output. It cannot use files, the network, other programs or the environment. You allow each of those by name, and native code is never allowed.

A session keeps its names from one entry to the next, as a notebook does:

```agentica
import Code from "std/code"

def main() -> Void
  session = Code.open().unwrap!
  for text in ["prices = [3, 4]", "prices.sum"]
    entry = Code.enter(session, text).unwrap!
    puts("#{entry.value.unwrap_or("-")} : #{entry.type.unwrap_or("-")}")
  end

  Code.close(session)
end
```

```output
- : -
7 : Int
```

An entry that fails gives its problem, and the session goes on. One that passes a limit ends the session.

This is not a container. The runtime refuses what you did not allow, but the operating system does not isolate the process, and native buffers have no limit. Run hostile code inside a container as well. The [reference page](https://agentica-lang.github.io/agentica/library/io-and-system/code/) has the details, and an example of a tool that runs code.

### A faster `agentica check` after an edit

In 0.48.0, `agentica check` over a folder became fast when nothing had changed. An edit still made it check every file that imports the one you edited. Now `check` remembers what each module shows to others: its signatures, types, constants and generic functions. When you edit the body of a function that is not generic, that does not change, so only the edited file is checked again.

These are times on a 4-core laptop-class x86 CPU, with two runs each on a machine that was doing other work, so read them as sizes:

| Edit of a function body | Before | 0.49.0 |
|---|---|---|
| A generated project of 140 files | 4.9 s | 0.5 s |
| The Agentica compiler, about 300 files | 13.2 s | 1.6 s |

Two cases are as slow as before: an edit of a signature, and an error in a module that many files import.

### The JSON Schema of a codec

A generic function that takes a `Codec[T]` can now get the schema of `T` from it, without the type:

```agentica
struct Point
  x: Int
  y: Int
end

def required[T](codec: Codec[T]) -> String = codec.schema.get("required").unwrap!.to_s

def main() -> Void
  puts(required(Point.codec))
end
```

```output
["x","y"]
```

## Breaking changes

- **`agentica repl` is gone.** In a language with static types it was not comfortable: a new version of a struct left the old values behind, and every feature had to work there too. Write a file and run it. A program that needs a session can use `std/code`.
- **`agentica test` runs up to 4 test files and scenarios at once**, fewer on a machine with fewer cores. In our own packages, the tests of the AMQP client went from 66 to 19 seconds. If your tests share a port, a folder or a database, use `--jobs 1`.
- **`std/queue` holds any type.** `QueueState` is now `Queue.Queue[T]`, its `items` are private, and an empty queue needs a type: `q: Queue.Queue[String] = Queue.new()`. `push` and `pop` cost about the same at any size.

## Also

- A `before_all` that fails gives the same report with any number of jobs, and its own error.
- Scenarios that start at the same time compile their program once, not once each.
- `Codec.decode(...)` and the other codec functions refuse at check time a first argument that is not a codec.
- On macOS, `Process.close` no longer fails on a process group that has just ended.
