---
title: Agentica 0.45.0
description: Agentica 0.45.0 adds comptime loops over struct fields, the @Derive attribute and std/derive, and HTTP.left? to stop work for a client that left.
date: 2026-12-15T13:08:06Z
draft: false
tags: [release]
---

Agentica 0.45.0 is out. It has two breaking changes, listed below. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.45.0/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.45.0).

## What is new

### comptime

`comptime for field in User.members` runs its body once per field of a struct, in order, with no loop at run time. In each copy `field.name` is the field name and `user[field]` reads that field with its own type. `comptime if` inside the loop keeps, for each field, the branch whose condition holds, and only that branch is checked for that field. Save this as `fields.agc`:

```agentica
struct User
  name: String
  age: Int
  email: Optional[String]
end

def main() -> Void
  user = User(name: "Ana", age: 30, email: none)
  comptime for field in User.members
    comptime if field.type == Int
      puts("#{field.name} next year: #{user[field] + 1}")
    elsif field.type.optional?
      puts("#{field.name} given: #{user[field].some?}")
    else
      puts("#{field.name}: #{user[field].upcase}")
    end
  end
end
```

```sh
agentica fields.agc
```

```output
name: ANA
age next year: 31
email given: false
```

`user[field] + 1` would not check for `name`, but that branch is only kept for `age`. A generic function with these forms is checked once and runs once per type its calls bind. `T.build do |field| ... end` goes the other way: it builds a struct from one value per field, as a `Result[T]` that stops at the first error. Save this as `decode.agc`:

```agentica
struct User
  name: String
  age: Int
end

def decode[T](row: Map[String, String]) -> Result[T]
  T.build do |field|
    text = row.get(field.name, "")
    comptime if field.type == Int
      text.to_i
    else
      text
    end
  end
end

def main() -> Void
  found: Result[User] = decode({"name": "Ana", "age": "41"})
  puts(found.unwrap!.age)
end
```

```sh
agentica decode.agc
```

```output
41
```

The [structs page of the tour](https://github.com/agentica-lang/agentica/blob/0.45.0/site/content/tour/structs.md) has the rules and the diagnostics.

### @Derive and std/derive

`std/derive` is written in Agentica with these comptime forms. `Derive.to_map`, `Derive.from_map` and `Derive.key` turn a struct into a `Map[String, String]` and back, and into a key for a `Map` or a `Set`. Put `@Derive(to_map, key, from_map)` above a struct and it gets `value.to_map`, `value.key` and `User.from_map(map)`, with no import. Save this as `derive.agc`:

```agentica
@Derive(to_map, key, from_map)
struct User
  name: String
  age: Int
end

def main() -> Void
  ann = User(name: "ann", age: 41)
  puts(ann.to_map)
  puts(ann.key)
  puts(User.from_map(ann.to_map))
  puts(User.from_map({"name": "bo"}))
end
```

```sh
agentica derive.agc
```

```output
{"name": "ann", "age": "41"}
3:ann2:41
ok(User(name: "ann", age: 41))
error("the field age is missing", kind: "argument")
```

A missing field, or text that does not parse, is an `error` that names the field. The [library page](https://github.com/agentica-lang/agentica/blob/0.45.0/site/content/library/text-and-data/derive.md) lists the field types and the errors.

### HTTP.left?

`HTTP.left?(body)` tells an HTTP app that its client left before the answer went out, so a long job (a model that generates the reply, for example) can stop. It never waits, and the server reads the connection only for an app that calls it. Save this as `server.agc`:

```agentica
import HTTP from "std/http"

def slow_job(request: HTTP.Request, body: HTTP.RequestBody) -> Result[HTTP.Answer]
  steps = 0
  while steps < 100 and !HTTP.left?(body)
    Task.sleep(100)
    steps = steps + 1
  end

  ok(HTTP.Answer.Whole(HTTP.Response(status: 200, headers: [], body: "done after #{steps} steps".bytes)))
end

def main() -> Void
  server = HTTP.serve("127.0.0.1", 8080, &slow_job).unwrap!
  _ = HTTP.wait(server)
end
```

```sh
agentica check server.agc
```

```output
check ok
```

`agentica server.agc` runs it as a server on port 8080. The loop ends when the client leaves, or after 100 steps.

## Breaking changes

- `Derive` is a reserved name: nothing can be called `Derive`, except `import Derive from "std/derive"`.
- `comptime` is a reserved word. Rename a variable, field or function called `comptime`.

## Also

- The Linux and macOS release binaries build the Boehm GC from its development line, and every archive ships its license as `licenses/bdwgc/LICENSE` instead of in `NOTICE`.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.45.0), check it against `SHA256SUMS`, unpack it and put the `bin` folder of the unpacked `agentica-0.45.0-<platform>` folder on your `PATH`. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.45.0-linux-x86_64.tar.gz
agentica-0.45.0-linux-x86_64/bin/agentica --version
```

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
