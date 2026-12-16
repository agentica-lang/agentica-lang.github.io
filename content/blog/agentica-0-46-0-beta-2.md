---
title: Agentica 0.46.0-beta.2
description: Agentica 0.46.0-beta.2, a pre-release of 0.46.0, adds UDP sockets, Dir.sync and File.truncate, and lets a derivation read the codec of its type.
date: 2026-12-16T10:49:33Z
draft: false
tags: [release]
---

Agentica 0.46.0-beta.2 is the second pre-release of 0.46.0. Try it on your programs before the final release. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.46.0-beta.2/CHANGELOG.md). There is one breaking change, listed below.

## What is new

### UDP sockets

`UDP.bind` opens a socket, `UDP.send` sends one datagram, and `UDP.recvfrom` takes one whole datagram with the sender's `host` and `port`, so a program can answer it. The example binds two sockets on the loopback address with port `0`, which picks a free port. The server echoes the datagram back to the sender, and the client checks that the reply came from the server's port:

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

`UDP.connect` gives a socket one peer, so `UDP.send` needs no host and port. The system may drop, repeat or reorder datagrams, so a protocol on UDP needs its own acknowledgements. The [network page](https://github.com/agentica-lang/agentica/blob/0.46.0-beta.2/site/content/library/io-and-system/network.md#udp) has the rules and the errors.

### Dir.sync and File.truncate

`File.truncate` writes the buffered output, then cuts the file to `size` bytes. `Dir.sync` waits until a folder's entries are on the disk, so a file made, removed or renamed in it survives a power loss. The example drops a torn last line from a log, then makes the new size and the folder durable. Run it in a folder you can write to, because it writes `app.log` there:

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

### A derivation reads the codec of its type

A `@Derivation` function may read `T.codec`, the codec of the struct it is called on. Here `from_json` is one line, and each struct that says `@Derive(json)` gets `User.from_json(text)`. It returns a `Result`, so bad JSON is an error value you can test with `ok?`:

```agentica
@Derive(json)
struct User
  name: String
  age: Int
end

@Derivation(json)
def from_json[T](text: String) -> Result[T] = T.codec.decode(text)

def main() -> Void
  user = User.from_json("{\"name\": \"Ana\", \"age\": 25}").unwrap!
  puts(user.name)
  puts(User.from_json("{\"name\": \"Ana\"}").ok?)
end
```

```sh
agentica from_json.agc
```

```output
Ana
false
```

The [derive page](https://github.com/agentica-lang/agentica/blob/0.46.0-beta.2/site/content/library/text-and-data/derive.md) and the [JSON page](https://github.com/agentica-lang/agentica/blob/0.46.0-beta.2/site/content/library/text-and-data/json.md#tcodec) have the rules.

## Breaking changes

- `UDP` is a reserved name. A declaration called `UDP` is `CHECK-REDEFINED-NAME`, so rename it before you move to this release.

## Also

- `TCP.remote_port(socket)` returns the port of the other side of a TCP socket, and `0` for a closed one.
- `Path.replace` reports an I/O error from flushing the folder after the rename, where it used to ignore it.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.46.0-beta.2), check it against `SHA256SUMS`, unpack it and put its `bin` folder on your `PATH`. If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
