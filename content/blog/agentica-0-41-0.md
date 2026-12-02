---
title: Agentica 0.41.0
description: Agentica 0.41.0 brings Optional#to_a, Bytes.index and Bytes.to_i, File.binread, System.executable, skipped tests and test output formats.
date: 2026-12-02T23:57:20Z
draft: false
tags: [release]
---

Agentica 0.41.0 is out. It gathers its beta with a few last changes, and it has breaking changes in JSON, timeout checks and `std/http`. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.41.0/CHANGELOG.md).

## What is new

### `Optional#to_a`

`to_a` gives `[value]` for `some(value)` and `[]` for `none`, so a `for` over it runs its body only when there is a value, with no `case`.

```agentica
def nickname(name: String) -> Optional[String]
  return some("Bob") if name == "Robert"

  none
end

def main() -> Void
  for name in ["Robert", "Ada"]
    for nick in nickname(name).to_a
      puts("#{name} goes by #{nick}")
    end
  end
  puts(nickname("Ada").to_a)
end
```

```output
Robert goes by Bob
[]
```

### `Bytes.index` and `Bytes.to_i`

`index(byte, from = 0)` finds a byte, and `to_i(start, length)` reads a decimal number from a range of the bytes, with no copy. A parser of a wire format reads a length without a `String` for each field.

```agentica
def main() -> Void
  frame = "$12\r\nhello world!".bytes
  lf = frame.index(10).unwrap!
  length = frame.to_i(1, lf - 2).unwrap!
  puts("a body of #{length} bytes starts at #{lf + 1}")
end
```

```output
a body of 12 bytes starts at 5
```

Compiled code also reads `Bytes.length`, `b.size` and `b[i]` with no call.

### `File.binread`

`File.binread(path)` reads a whole file, up to 16 MiB, as `Bytes` in one step.

```agentica
def main() -> Void
  File.write_text("hello.txt", "hi\n").unwrap!
  case File.binread("hello.txt")
    ok(data) -> puts("#{data.length} bytes, the first is #{data[0]}")
    error(message) -> IO.warn("cannot read: #{message}")
  end
end
```

```output
3 bytes, the first is 104
```

### Skipped tests and output formats

`Test.skip(reason)` ends a `*_test.agc` test as skipped, when it needs something the machine lacks. `agentica test --format progress` prints one character for each test (`failures` prints only the failures, `documentation` a line for each).

```agentica
def test_math() -> Result[Void] = Test.eq(1 + 1, 2)

def test_needs_windows() -> Result[Void]
  return Test.skip("needs Windows") if System.os() != "windows"

  Test.eq(1, 1)
end
```

On Linux, `agentica test --format progress skip_test.agc` prints:

```output
.S
1 passed, 0 failed, 1 skipped, 0 not executed, 0 file errors
```

## Breaking changes

- JSON writes a nullary enum as its variant name (`"Fast"`) instead of `{"tag":"Fast","values":[]}`. `JSON.decode` still reads the old form.
- A timeout or sleep written as a number below what the call takes is `CHECK-INVALID-DURATION` at `check`: `Task.await(t, 0)`, a negative `Task.sleep` or `Channel` timeout, and the `timeout_ms` of `Actor.cast`, `send`, `call` and `stop`.
- `std/http` sends a `Proxy-Authorization` header that you set only to the proxy, never to the target.

## Also

- `System.executable()` gives the absolute path of the running `agentica` binary.
- A workspace member can ask for a sibling by `version`.
- A repeat `agentica check` of a program whose defaults name a long string constant of an imported module uses its cache again.
- `Regex.replace` no longer parses a template with no `$` on each call.
- The collector allows about twice the live data between collections (`AGENTICA_GC_HEAP=0` turns it off).
- `File.read_text` of a device that reports size 0 reads to its end or the limit.
