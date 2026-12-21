---
title: Agentica 0.47.0
description: Agentica 0.47.0 returns unused memory to the system after a peak, adds the GC module, and cuts the CPU time of agentica check over a folder by more than half.
date: 2026-12-21T16:47:48Z
draft: false
tags: [release]
---

Agentica 0.47.0 is out. It follows 0.47.0-beta.1, and it is mostly about memory and about faster checks. There is one breaking change, listed below. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.47.0/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.47.0).

## What is new

### Memory goes back to the system

Until now, a program kept the memory of its largest peak until it ended. Now the collector returns the pages of a block that stays free for more than 6 collections. The beta had this as a setting that was off; in 0.47.0 it is on by default.

It has a cost when a program needs the same memory again soon. In the worst case we tried, a program that builds a peak of about 120 MB, drops it and repeats, the run took 6% longer. Set `AGENTICA_GC_UNMAP` to a larger number to wait longer, or to `off` to keep the pages:

```sh
AGENTICA_GC_UNMAP=off agentica server.agc
```

Pages go back only during a collection, so a program that goes quiet right after a peak still needs `GC.start`. The [command line page](https://github.com/agentica-lang/agentica/blob/0.47.0/site/content/cli.md) has the details of the variable.

### GC.start and GC.stat

`GC.start` runs full collections and returns the free pages of the heap at once. `GC.stat` tells how many collections have run, the size of the heap and its free bytes. This program builds 64 MB of text, drops it, and checks that the heap is less than half as big after the call. Save it as `import.agc`:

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

`GC.start` can pause every task, and for longer when more data is live, so call it after a peak, such as a large import, and not on every request. `GC.collect` is another name for it. The [GC page](https://github.com/agentica-lang/agentica/blob/0.47.0/site/content/library/io-and-system/gc.md) has the rules.

### agentica check over a folder

`agentica check` over a folder parsed a shared module again for each file that imports it. Now it parses the module about once. On the compiler of Agentica, 301 files and about 91,000 lines, a check with an empty cache went from 190 to 85 seconds of CPU time, and one with a warm cache from 209 to 79 seconds. The gain depends on how much the files share: a tree of 40 small projects that share nothing between them took about the same as before.

```sh
agentica check src
```

### A lint for Optional

`agentica lint` now sees a `case` that turns an `Optional` into a list by hand. Save this as `tags.agc`:

```agentica
def tags(extra: Optional[String]) -> List[String]
  case extra
    some(x) -> [x]
    none -> []
  end
end

def main() -> Void
  puts(tags(some("new")))
  puts(tags(none))
end
```

```sh
agentica lint tags.agc
```

```output
tags.agc:2:3 LINT-OPTIONAL-TO-A a case turns an Optional into a List by hand
  help: write `extra.to_a`
lint: 1 suggestion in 1 of 1 file
```

With the suggestion, the body of `tags` is `extra.to_a`.

## Breaking changes

- `GC` is a reserved name. A type, module or constant called `GC` is `CHECK-REDEFINED-NAME`, so rename it before you move to this release.

## Also

- `agentica repl` takes C structs by value, `Native.size_of` of one, and native modules that use a struct or an enum. Before, they ended the session.
- `Enum.parse` in the REPL knows the cases of its enum.
- `agentica check` with a warm cache refuses what `--no-cache` refuses when a changed file gives a generic function a type that its `JSON.encode` or `JSON.from` cannot take.
