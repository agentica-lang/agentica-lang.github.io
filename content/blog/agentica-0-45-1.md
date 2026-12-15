---
title: Agentica 0.45.1
description: Agentica 0.45.1 fixes T.build so a block can end with a case, or an if with else, that gives the value of a field.
date: 2026-12-15T15:30:19Z
draft: false
tags: [release]
---

Agentica 0.45.1 is out. It fixes one bug and has no breaking changes. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.45.1/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.45.1).

## What is fixed

### T.build with a case at the end of its block

`T.build do |field| ... end` builds a struct from one value per field. When the block ended with a `case`, or an `if` with `else`, each branch giving a value, 0.45.0 answered `CHECK-TYPE-MISMATCH`: it did not take the value from the branches. In 0.45.1 it does, when every branch ends with a value. Save this as `decode.agc`:

```agentica
struct User
  name: String
  admin: Bool
end

def decode[T](row: Map[String, String]) -> Result[T]
  T.build do |field|
    text = row.get(field.name, "")
    comptime if field.type == Bool
      case text
      "yes" -> true
      _ -> false
      end
    else
      text
    end
  end
end

def main() -> Void
  found: Result[User] = decode({"name": "Ana", "admin": "yes"})
  puts(found.unwrap!)
end
```

```sh
agentica decode.agc
```

```output
User(name: "Ana", admin: true)
```

On 0.45.0 the same file stops at the `case` with `CHECK-TYPE-MISMATCH`: the block of `T.build` gives no value for the field `admin`.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.45.1), check it against `SHA256SUMS`, unpack it and put the `bin` folder of the unpacked `agentica-0.45.1-<platform>` folder on your `PATH`. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.45.1-linux-x86_64.tar.gz
agentica-0.45.1-linux-x86_64/bin/agentica --version
```

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
