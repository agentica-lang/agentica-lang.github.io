---
title: Agentica 0.50.0
description: Agentica 0.50.0 builds a program into one file that runs without Agentica, lets native modules drive a desktop UI, and does less work after each edit.
date: 2026-12-26T10:18:07Z
draft: false
tags: [release]
---

Agentica 0.50.0 is out. You can now build a program into one file and run it on a machine that has no Agentica. Native modules can drive a desktop UI, and `agentica check` and `agentica test` do less work after an edit. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.50.0/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.50.0).

There are breaking changes in `Process.output` and in the names of JSON schemas. They are [below](#breaking-changes).

## What is new

### One file that runs without Agentica

`agentica build --exe` puts the program, its packages and the runtime in one file:

```agentica
def main() -> Void
  for name in System.args()
    puts("Hello, #{name}!")
  end
end
```

```sh
agentica build --exe greet.agc
./greet Ana Luis
```

```output
Hello, Ana!
Hello, Luis!
```

It works on Linux and Windows, and makes a file for the system it runs on. On Linux the file needs glibc 2.28 or later. macOS is planned for a later version.

The file is large, about 29 MB, because it has the whole runtime inside: the virtual machine, the garbage collector and TLS. The program does not run faster in it: only the compile at the start goes away.

It also holds the source text, so an error shows its line. `--no-source` leaves the text out, and the error then has only the place:

```output
crash.agc:1:30 error[RUNTIME-DIVISION-BY-ZERO]
division by zero
  = stack, innermost first:
    half at crash.agc:1:30
    main at crash.agc:4:8
```

That is not secrecy. The names of functions and fields and the text of string constants stay in the file.

The options that limit a program can be fixed in it, for example `agentica --max-heap 512M --deny-run build --exe app.agc`. The [command line page](https://agentica-lang.github.io/agentica/cli/#build-an-executable) has the details, and what a built file cannot use.

### Native modules for a desktop UI

UI toolkits want to own the first thread of the process, and they send events from threads of their own. A native module can now do both:

- `main def` in an `extern module` block runs a C function on the first thread, and the toolkit's loop can run there while the tasks of the program go on.
- `Native.waker()` gives a waker that the C code can use from any thread, and `waker.wait(timeout_ms)` waits for it.

The C API of native modules is now 1.7. A module built with its header needs this version or a later one. The [reference page](https://agentica-lang.github.io/agentica/library/io-and-system/native/modules/) explains both.

### Less work after an edit

`agentica check` keeps what it learned about the files that did not change. Until now it did so for few files with one-line functions, such as `def f() -> T = value`. `agentica test` read a shared module again for each group of test files. Both are fixed.

We count the steps of the virtual machine, since they do not depend on the load of the computer:

| Work | Before | 0.50.0 |
|---|---|---|
| `agentica check` after an edit, a program of 55 files | 41.3 M steps | 14.7 M steps |
| Compiling the tests of a package with 35 test files | 697.1 M steps | 456.4 M steps |

The second package uses the style rule `blank_line_after_end`, which is part of the gain. Not everything got cheaper: the first check of a project took 2 to 14 % more steps in our programs, because it now keeps more for the next one.

### Less memory for small values

A small list, map or struct that a program dropped could keep the big strings in it for too long. A program that made 2 GB of such values reached 570 MB. It now stays at about 43 MB.

## Breaking changes

- **`Process.output` waits for the end of the program too.** The result has two new fields: `status`, the exit code, and `closed`, whether the output had ended. When the program has ended but another one that it started still holds its output, you get at the timeout what came, not an error. Check `closed` when you need all of the output.
- **The JSON of a `Process.Output`** from an older version no longer decodes, since it has no `closed`.
- **`JSON.schema` and `codec.schema`** name a type of another file as it is declared, `Item`, not `@2::Item`. A program that follows `$ref` needs no change.

This program starts a shell that leaves a `sleep` behind and ends with the code 3:

```agentica
def main() -> Void
  child = Process.spawn_captured("sh", ["-c", "echo ready; sleep 5 & exit 3"]).unwrap!
  done = Process.output(child, 500).unwrap!
  puts(done.stdout.strip)
  puts("status #{done.status}, closed #{done.closed}")
  Process.close(child)
end
```

```output
ready
status some(3), closed false
```

## Also

- Reads of nested fields, such as `a.b.c`, are faster.
- `Process.wait` gives the exit code when the program has ended, also while another program that it started holds its standard error.
- The memory of `OpenSSL.KDF.scrypt` and `pbkdf2_hmac_sha256` counts for `--max-heap`.
- After a kill of the program that called `Code.run`, the code that it ran ends soon after its time limit.
- On Windows, a program whose tasks all wait for each other ends with an error. Before, it hung.
- `agentica help` accepts the method form that it prints, such as `list.select`.
