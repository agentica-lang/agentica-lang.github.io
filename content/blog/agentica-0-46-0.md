---
title: Agentica 0.46.0
description: Agentica 0.46.0 lets you write your own derivations with @Derivation, adds UDP sockets, Dir.sync and File.truncate, and gives the byte offset of a decode error.
date: 2026-12-16T15:59:15Z
draft: false
tags: [release]
---

Agentica 0.46.0 is out. It follows two betas, 0.46.0-beta.1 and 0.46.0-beta.2, and it has breaking changes, listed below. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.46.0/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.46.0).

## What is new

### Your own derivations

`@Derivation(group)` above a generic function puts it in a derivation group, and `@Derive(group)` above a struct gives the struct one method for each function of the group. A function that takes a value, `def f[T](value: T)`, gives the value a method, `value.f`. A function with the type parameter in no parameter, such as `def from_json[T](text: String) -> Result[T]`, gives the type a method, `User.from_json(text)`. Inside a derivation, `T.codec` is the codec of the struct it is called on, so `from_json` is one line, and bad JSON is an error value that you can test with `ok?`. Save this as `derive.agc`:

```agentica
@Derive(json, to_csv_row)
struct User
  name: String
  age: Int
  admin: Bool
end

@Derivation(json)
def from_json[T](text: String) -> Result[T] = T.codec.decode(text)

@Derivation(to_csv_row)
def to_csv_row[T](value: T) -> String
  cells: List[String] = []
  comptime for field in T.members
    cells = cells.push("#{value[field]}")
  end

  cells.join(",")
end

def main() -> Void
  user = User.from_json("{\"name\": \"Ana\", \"age\": 30, \"admin\": true}").unwrap!
  puts(user.to_csv_row)
  puts(User.from_json("{\"name\": \"Ana\"}").ok?)
end
```

```sh
agentica derive.agc
```

```output
Ana,30,true
false
```

`comptime for field in T.members` runs its body once for each field of the struct, so `to_csv_row` writes the fields in order. The codec is checked for each struct that calls `from_json`. The [derive page](https://github.com/agentica-lang/agentica/blob/0.46.0/site/content/library/text-and-data/derive.md#your-own-derivations) has the rules, and the [JSON page](https://github.com/agentica-lang/agentica/blob/0.46.0/site/content/library/text-and-data/json.md#tcodec) has the codec.

### UDP sockets

`UDP.bind` opens a socket, `UDP.send` sends one datagram, and `UDP.recvfrom` takes one whole datagram with the sender's `host` and `port`, so a program can answer it. Port `0` picks a free port. This program echoes a datagram over the loopback address. Save this as `echo.agc`:

```agentica
def main() -> Void
  server = UDP.bind("127.0.0.1", 0).unwrap!
  client = UDP.bind("127.0.0.1", 0).unwrap!
  UDP.send(client, "hello".bytes, "127.0.0.1", UDP.local_port(server), 2000).unwrap!
  got = UDP.recvfrom(server, 1024, 2000).unwrap!
  UDP.send(server, got.data, got.host, got.port, 2000).unwrap!
  echo = UDP.recvfrom(client, 1024, 2000).unwrap!
  puts(echo.data.decode("UTF-8").unwrap!)
  puts(echo.port == UDP.local_port(server))
  UDP.close(server)
  UDP.close(client)
end
```

```sh
agentica echo.agc
```

```output
hello
true
```

The system may drop, repeat or reorder datagrams, so a protocol on UDP needs its own acknowledgements. `UDP.connect` gives a socket one peer, so `UDP.send` needs no host and port then. The [network page](https://github.com/agentica-lang/agentica/blob/0.46.0/site/content/library/io-and-system/network.md#udp) has the rules and the errors.

### Dir.sync and File.truncate

`File.truncate` writes what is buffered, then cuts a file to `size` bytes, or extends it with zero bytes. `Dir.sync` waits until a folder's entries are on the disk, so a file made, removed or renamed in it survives a power loss. This example drops a torn last line from a log, then makes the new size and the folder durable. Save this as `keep.agc`. It writes `app.log` in the folder you run it from:

```agentica
def keep_first(path: String, size: Int) -> Result[Void]
  file = try File.open(path, "append", 1000)
  try File.truncate(file, size, 1000)
  try File.sync(file, 5000)
  try File.close(file, 1000)
  Dir.sync(".", 5000)
end

def main() -> Void
  _ = File.write_text("app.log", "one\ntwo\ntor", 1000)
  puts(keep_first("app.log", 7).ok?)
  puts(File.read_text("app.log", 1000).unwrap!)
end
```

```sh
agentica keep.agc
```

```output
true
one
two
```

### The byte offset of a decode error

A `text.encoding` error from a decode holds the offset of the first bad byte in `details["byte"]`, counted from 0 and written as text. That offset is the length of the valid start, so `data.slice(0, n)` decodes, and a program can keep the bytes before the bad one. This example decodes two good bytes and one bad byte. Save this as `decode.agc`:

```agentica
def main() -> Void
  data = "ab".bytes + Bytes.from_list([255]).unwrap!
  case String.from_bytes(data)
    ok(text) -> puts(text)
    error(e) ->
      n = e.details["byte"].to_i.unwrap!
      puts(e.message)
      puts("kept: #{String.from_bytes(data.slice(0, n)).unwrap!}")
  end
end
```

```sh
agentica decode.agc
```

```output
invalid UTF-8 at byte 2
kept: ab
```

The [errors page](https://github.com/agentica-lang/agentica/blob/0.46.0/site/content/library/errors/error.md) lists the calls that hold `details["byte"]`.

## Breaking changes

- `Derivation` and `UDP` are reserved names. A declaration called `Derivation` or `UDP` is `CHECK-REDEFINED-NAME`, so rename it before you move to this release.
- `@Derive` above a `def` is `CHECK-UNKNOWN-ATTRIBUTE` (it was `PARSE-ATTRIBUTE-PLACE`). Above a `def`, the attribute is `@Derivation(group)`.
- A member of a struct's name that no derivation gives, such as `User.foo(1)`, is `CHECK-UNKNOWN-METHOD`.
- `String.from_bytes` now says `invalid UTF-8 at byte N`. This matters only to code that matched the old text.

## Also

- `TCP.remote_port(socket)` returns the port of the other side of a TCP socket, and `0` for a closed one.
- `Path.replace` reports an I/O error from flushing the folder after the rename, instead of ignoring it.
- `refs`, `type-at` and `outline` know derivations: `refs` follows a group name in `@Derive(...)` and `@Derivation(...)`, `type-at` gives the type of a derived call and the place of its function, and `outline` lists the derived methods of each struct.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.46.0), check it against `SHA256SUMS`, unpack it and put the `bin` folder of the unpacked `agentica-0.46.0-<platform>` folder on your `PATH`. The archives for Linux x86-64, Linux arm64, macOS x86-64, macOS arm64 and Windows x86-64 are there. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.46.0-linux-x86_64.tar.gz
agentica-0.46.0-linux-x86_64/bin/agentica --version
```

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
