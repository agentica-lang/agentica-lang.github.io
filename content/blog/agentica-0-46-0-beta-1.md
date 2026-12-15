---
title: Agentica 0.46.0-beta.1
description: Agentica 0.46.0-beta.1, a pre-release of 0.46.0, lets you write your own derivations with @Derivation and @Derive.
date: 2026-12-15T22:35:35Z
draft: false
tags: [release]
---

Agentica 0.46.0-beta.1 is a pre-release of 0.46.0. We ask you to try it on your programs before the final release. It has three breaking changes, listed below. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.46.0-beta.1/CHANGELOG.md#0460-beta1---2026-12-15), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.46.0-beta.1). This is a beta, and UDP ([#2316](https://github.com/agentica-lang/agentica/issues/2316)) is planned for 0.46.0.

## What is new

0.45.0 added `@Derive(to_map, key, from_map)`. In this beta you write the derivations yourself. A generic function marked `@Derivation(group)` joins a group, and a struct that says `@Derive(group)` gets one method for each function of the group.

### A derivation of a value

`def f[T](value: T)` gives every struct of the group the method `value.f`. The function is written once, with a `comptime for` over the fields, and runs once for each struct. Save this as `csv.agc`:

```agentica
@Derive(to_csv_row)
struct User
  name: String
  age: Int
  admin: Bool
end

@Derive(to_csv_row)
struct Point
  x: Float
  y: Float
end

@Derivation(to_csv_row)
def to_csv_row[T](value: T) -> String
  cells: List[String] = []
  comptime for field in T.members
    cells = cells.push("#{value[field]}")
  end

  cells.join(",")
end

def main() -> Void
  puts(User(name: "Ana", age: 30, admin: true).to_csv_row)
  puts(Point(x: 1.5, y: -2.0).to_csv_row)
end
```

```sh
agentica csv.agc
```

```output
Ana,30,true
1.5,-2.0
```

### A derivation of a type

When the type parameter is in no parameter, as in `def row_schema[T]() -> String`, the function is a method of the type, called on the struct's name: `User.row_schema`. The struct binds `T`, so the call needs no arguments. A function such as `def from_row[T](row: Row) -> Result[T]` gives `User.from_row(row)` the same way. Save this as `schema.agc`:

```agentica
@Derive(row)
struct User
  id: Int
  name: String
  email: Optional[String]
end

@Derivation(row)
def row_schema[T]() -> String
  columns: List[String] = []
  comptime for field in T.members
    comptime if field.type == Int
      columns = columns.push("#{field.name} INTEGER NOT NULL")
    elsif field.type.optional?
      columns = columns.push("#{field.name} TEXT")
    else
      columns = columns.push("#{field.name} TEXT NOT NULL")
    end
  end

  "CREATE TABLE users (#{columns.join(", ")})"
end

def main() -> Void
  puts(User.row_schema)
end
```

```sh
agentica schema.agc
```

```output
CREATE TABLE users (id INTEGER NOT NULL, name TEXT NOT NULL, email TEXT)
```

### A group from another module

`@Derive(Alias.group)` uses a public group of an imported module, a package module or a module block, such as `@Derive(Orm.row)`. The import counts as used. Here the group lives in `yaml.agc`:

```agentica
## The fields as YAML lines.
@Derivation(yaml)
def to_yaml[T](value: T) -> String
  lines: List[String] = []
  comptime for field in T.members
    lines = lines.push("#{field.name}: #{value[field]}")
  end

  lines.join("\n")
end
```

and `main.agc` derives it through its import alias:

```agentica
import Yaml from "./yaml"

@Derive(Yaml.yaml)
struct User
  name: String
  age: Int
end

def main() -> Void
  puts(User(name: "ann", age: 41).to_yaml)
end
```

```sh
agentica main.agc
```

```output
name: ann
age: 41
```

Only a public group can be named this way, one whose functions are all above `private`. The [library page](https://github.com/agentica-lang/agentica/blob/0.46.0-beta.1/site/content/library/text-and-data/derive.md) has the rules and the errors.

### Queries

`outline` lists the derived methods of each struct, with the group they come from:

```sh
agentica outline main.agc
```

```output
main.agc:1:1 import Yaml from "./yaml"
main.agc:4:1 struct User
main.agc:5:3 field User.name: String
main.agc:6:3 field User.age: Int
main.agc:4:8 derived value User.to_yaml from Yaml.yaml
main.agc:9:1 def main() -> Void
```

`type-at` gives the type of the call and the place of the function behind it, and `refs` follows the group name in `@Derive(...)` and `@Derivation(...)` to the function and its calls:

```sh
agentica type-at main.agc:10:36
agentica refs main.agc:3:14
```

```output
main.agc:10:8-10:42 User(name: "ann", age: 41).to_yaml: String
yaml.agc:3:5 function to_yaml
yaml.agc:3:5 definition function to_yaml[T](value: T) -> String
main.agc:3:14 attribute
main.agc:10:35 call in main
yaml.agc:2:13 attribute
```

## Breaking changes

- `Derivation` is a reserved name, as `Derive` is: a declaration or import called `Derivation` is `CHECK-REDEFINED-NAME`.
- `@Derive` above a `def` is `CHECK-UNKNOWN-ATTRIBUTE`. It was `PARSE-ATTRIBUTE-PLACE`.
- A member of a struct's name that no derivation gives, such as `User.foo(1)`, is `CHECK-UNKNOWN-METHOD`.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.46.0-beta.1), check it against `SHA256SUMS`, unpack it and put the `bin` folder of the unpacked `agentica-0.46.0-beta.1-<platform>` folder on your `PATH`. The archives for Linux x86-64, Linux arm64, macOS x86-64, macOS arm64 and Windows x86-64 are there. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.46.0-beta.1-linux-x86_64.tar.gz
agentica-0.46.0-beta.1-linux-x86_64/bin/agentica --version
```

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
