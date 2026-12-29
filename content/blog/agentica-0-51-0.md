---
title: Agentica 0.51.0
description: Agentica 0.51.0 compiles marked functions to machine code, builds one-file programs on macOS, and fixes a security problem of Path.remove on Windows.
date: 2026-12-29T12:15:36Z
draft: false
tags: [release]
---

Agentica 0.51.0 is out. You can mark a function of numbers and have it compiled to machine code, and `agentica build --exe` now works on macOS too. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.51.0/CHANGELOG.md#0510---2026-12-29), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.51.0). The download for macOS on arm64 is not there yet; it will be added later.

**If you use Agentica on Windows, update.** This version fixes a [security problem](#security) of `Path.remove`. There are no breaking changes in the language, but two limits are [stricter](#stricter-limits).

## What is new

### Functions compiled to machine code

`@Native(pure)` marks a function that only computes. Agentica writes it as C and compiles it with the C compiler of your system:

```agentica
@Native(pure)
def primes_below(limit: Int) -> Int
  count = 0
  n = 2
  while n < limit
    divisor = 2
    while divisor * divisor <= n && n % divisor != 0
      divisor += 1
    end
    if divisor * divisor > n
      count += 1
    end
    if n % 1000 == 0
      Task.pass()
    end
    n += 1
  end
  count
end

def main() -> Void
  puts(primes_below(1_000_000))
end
```

```output
78498
```

On a 4-core x86 laptop-class computer the whole program takes about 0.4 s. With `--aot=off`, so with the JIT alone, it takes about 0.9 s. The first run takes longer, because it calls the C compiler; the result is kept for the next ones.

- **What fits:** functions of `Int`, `Float` and `Bool`, which may also read a `List[Int]`, a `List[Float]` or a `Bytes`.
- **What does not fit still works.** The function runs as before, and a warning says why. The same happens on a computer with no C compiler.
- **When to use it:** a long loop or a deep recursion over numbers. A tiny function that other code calls millions of times gains nothing.

`run`, `test` and `compile` use it. A file made with `build --exe` does not yet: there, these functions run as bytecode. The [command line page](https://agentica-lang.github.io/agentica/cli/#compiled-functions) has the details.

### `Task.pass`

Compiled code keeps its thread until it returns. `Task.pass()` gives the turn to the other tasks that are ready, so a long loop, like the one above, can let them run now and then. It works in any function, compiled or not.

### One-file programs on macOS

`agentica build --exe` makes a file for macOS, on arm64 and x86-64, as it already did for Linux and Windows. The file is signed ad hoc and not notarized, so macOS stops a downloaded one until the user allows it.

### An experiment: the JIT with AsmJit

On Linux, x86-64 and arm64, the JIT can write its code with [AsmJit](https://asmjit.com). It is off by default. To try it:

```sh
AGENTICA_JIT_GENERATOR=asmjit agentica app.agc
```

If a program behaves differently with it, please [open an issue](https://github.com/agentica-lang/agentica/issues).

## Security

On Windows, `Path.remove` could delete a file outside of the path that it was given. For that, another process that may create symbolic links had to change a folder of that path during the removal. Every version since 0.5.0 is affected. Linux and macOS use other code for this, which deletes each entry through its open folder and does not follow links.

## Stricter limits

- With `--max-heap`, the memory of `Native.memory_pointer` and `Native.from_string` counts until it is freed. A buffer that does not fit fails with `RUNTIME-INVALID-COUNT`.
- `agentica build --exe` refuses to write its output over an existing `agentica.toml` or `agentica.lock`.
- On Windows, `Path.remove` fails on a file system that cannot give the path of an open file.

## Also

- Loops of `Float` operators run faster, also without a mark.
- On Windows, a `Path.remove` in progress no longer makes a `Path.rename` into the same folder fail.
