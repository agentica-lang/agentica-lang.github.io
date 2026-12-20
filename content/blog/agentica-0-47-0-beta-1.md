---
title: Agentica 0.47.0-beta.1
description: Agentica 0.47.0-beta.1, a pre-release of 0.47.0, adds the GC module and a setting that returns unused memory to the system.
date: 2026-12-20T12:57:19Z
draft: false
tags: [release]
---

Agentica 0.47.0-beta.1 is the first pre-release of 0.47.0, and it is about memory: a program can now give back what it no longer uses. Try it on your programs before the final release. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.47.0-beta.1/CHANGELOG.md). There is one breaking change, listed below.

## What is new

### GC.start and GC.stat

Until now, the memory of a peak stayed with the program until it ended. `GC.start` runs a full collection and returns the free pages of the heap to the system. `GC.stat` tells how many collections have run, the size of the heap and its free bytes. The example builds 64 MB of text, drops it, and checks that the heap is less than half as big after the call:

```agentica
def import_rows() -> Int
  rows = (1..64).to_a.map { |i| "x" * (1048576 + i) }
  rows.size
end

def main() -> Void
  puts(import_rows())
  before = GC.stat
  GC.start
  after = GC.stat
  puts(after.heap_bytes < before.heap_bytes / 2)
end
```

```sh
agentica import.agc
```

```output
64
true
```

`GC.start` can pause every task, and for longer when more data is live. On a 4-core x86 laptop-class CPU it took about 2 ms with 10 MB of live data, 16 ms with 100 MB and 75 ms with 500 MB. Call it after a peak, such as a large import, and not on every request. `GC.collect` is another name for it. The [GC page](https://github.com/agentica-lang/agentica/blob/0.47.0-beta.1/site/content/library/io-and-system/gc.md) has the details.

### AGENTICA_GC_UNMAP

Set this variable to return memory without changing the program. The value is the number of collections that a free block waits before it goes back to the system, so `1` is the most eager. The default is `off`:

```sh
AGENTICA_GC_UNMAP=1 agentica server.agc
```

In a test that drops 72 of 96 strings of 1 MB and goes on working, the program went from 103 MiB to 51 MiB. Memory goes back only during a collection, so a program that goes quiet after a peak needs `GC.start`.

## Breaking changes

- `GC` is a reserved name. A type, module or constant called `GC` is `CHECK-REDEFINED-NAME`, so rename it before you move to this release.

## Also

- The VM clears old pointers from its stacks in two places where they could keep a large dropped list in memory.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.47.0-beta.1), check it against `SHA256SUMS`, unpack it and put its `bin` folder on your `PATH`. If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
