---
title: Agentica 0.42.0
description: Agentica 0.42.0 brings Actor.poll and give_up, Task.link and trap_exit, OpenSSL.PKey signatures and JWK, strict JSON decoding and File.sync.
date: 2026-12-08T20:50:26Z
draft: false
tags: [release]
---

Agentica 0.42.0 is out. It gathers its two betas ([beta.1](/blog/agentica-0-42-0-beta-1/) and [beta.2](/blog/agentica-0-42-0-beta-2/)), and it has one breaking change, in `std/actor`. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.42.0/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.42.0).

## What is new

### Actors: `Actor.poll` and `Actor.give_up`

`Actor.send` makes a request, and `Actor.poll(request, timeout_ms)` waits for its answer in slices, so the caller can do other work between them. `poll` gives `ok(none)` when the time runs out and keeps the request open. `Actor.give_up(request)` stops waiting: the actor's `Actor.reply` then gives `false`, and a later wait gives `actor: given up` (kind `actor.given_up`), which is not a timeout. A receive timeout can also run when it is due even while messages keep coming, with `kind: Actor.TimeoutKind.Deadline`; the [beta.1 post](/blog/agentica-0-42-0-beta-1/) has an example.

In this example the first request is answered while the caller polls. The second one is too slow, so the caller gives up after 50 ms.

```agentica
import Actor from "std/actor"

enum Msg
  Slow(Int, Actor.Reply[Int])
end

def handle(state: Int, msg: Msg) -> Actor.Step[Int]
  case msg
    Msg.Slow(ms, reply) ->
      Task.sleep(ms)
      puts("reply delivered: #{Actor.reply(reply, ms)}")
      Actor.continue(state)
  end
end

def ask(actor: Actor.Ref[Int, Msg], ms: Int) -> Void
  sent = Actor.send(actor.address) do |reply| Msg.Slow(ms, reply) end
  request = sent.unwrap!
  waited = 0
  answer = Actor.poll(request, 0)
  while answer == ok(none) and waited < 50
    waited = waited + 10
    answer = Actor.poll(request, 10)
  end

  case answer
    ok(some(value)) -> puts("answer #{value}")
    _ ->
      puts("giving up: #{Actor.give_up(request)}")
      puts("later: #{Actor.await(request, 100)}")
  end
end

def main() -> Void
  actor = Actor.start(Actor.Behaviour(init: -> { 0 }, handle: &handle))
  ask(actor, 5)
  ask(actor, 200)
  Task.sleep(300)
  puts(Actor.stop(actor, 1000))
end
```

```output
reply delivered: true
answer 5
giving up: error("actor: timeout", kind: "channel.timeout")
later: error("actor: given up", kind: "actor.given_up")
reply delivered: false
ok()
```

### Tasks: `Task.link`, `Task.trap_exit` and `Task.demonitor`

`Task.spawn_link` and the new `Task.link` and `Task.unlink` join two tasks: a crash of one ends the other. A task that calls `Task.trap_exit(channel)` gets the end of each linked task as a `TaskDown` message in that channel instead, which is how a supervisor watches its workers. `Task.monitor` now returns a `Ref`, `Task.demonitor(ref)` removes that monitor, and `task.alive?` tells whether a task has not ended yet.

Here the three workers are linked to `main`, which traps their ends. The crash of worker 2 does not stop `main`. The crash report itself goes to stderr, and the output below is what the program prints.

```agentica
enum Msg
  Down(TaskDown)
end

def worker(id: Int) -> Int
  Task.sleep(10 * id)
  return id * 100 if id != 2

  id / (id - id)
end

def main() -> Void
  inbox: Channel[Msg] = Channel.new(8)
  Task.trap_exit(inbox) do |down| Msg.Down(down) end
  ids: Map[Int, Int] = {}
  for id in 1..3
    task = Task.spawn_link(&worker, id)
    ids = ids.put(task.id, id)
  end

  for _ in 1..3
    case inbox.recv(5000).unwrap!
      Msg.Down(down) -> puts("worker #{ids[down.task_id]}: #{down.reason}")
    end
  end

  peer = Task.spawn(&worker, 1)
  watch = Task.monitor(peer, inbox) do |down| Msg.Down(down) end
  puts("alive: #{peer.alive?}")
  puts("monitor removed: #{Task.demonitor(watch)}")
  puts(Task.await(peer))
  puts("inbox empty: #{inbox.empty?}")
end
```

```output
worker 1: TaskExit.Ok
worker 2: TaskExit.Crashed
worker 3: TaskExit.Ok
alive: true
monitor removed: true
100
inbox empty: true
```

### `OpenSSL.PKey`: signatures and JWK

`OpenSSL.PKey` is a handle to an asymmetric key. It signs with Ed25519, ECDSA P-256 and RSA (PKCS#1 v1.5 and PSS) keys, agrees on a secret with X25519 and ECDH P-256 keys, and reads and writes keys as PEM or as JWK. `sign_jws` and `verify_jws` use the raw 64-byte form of the JWS `ES256` signature. `IO.inspect` of a key never prints secret bytes.

This example exports the public key of an Ed25519 key (the test key of RFC 8032) as a JWK, checks a signature with the imported key, and then signs with P-256 (`ES256`) and RSA-PSS. The Ed25519 signature is the same on every run. The P-256 and RSA keys are new each time.

```agentica
def main() -> Void
  seed = OpenSSL.Digest.hexdecode("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60").unwrap!
  signer = OpenSSL.PKey.new_raw_private_key("Ed25519", seed).unwrap!
  jwk = signer.public_to_jwk.unwrap!
  puts(JSON.encode(jwk))

  signature = signer.sign("hello".bytes)
  puts(OpenSSL.Digest.hexencode(signature))

  verifier = OpenSSL.PKey.from_jwk(jwk).unwrap!
  puts(verifier.verify(signature, "hello".bytes))
  puts(verifier.verify(signature, "hullo".bytes))

  p256 = OpenSSL.PKey.generate_key("prime256v1").unwrap!
  jws = p256.sign_jws("header.payload".bytes)
  puts(jws.size)
  puts(p256.public_key.verify_jws(jws, "header.payload".bytes))

  rsa = OpenSSL.PKey.generate_key("RSA", bits: 2048).unwrap!
  pss = rsa.sign_pss("hello".bytes, digest: "SHA256")
  puts(pss.size)
  puts(rsa.public_key.verify_pss(pss, "hello".bytes, digest: "SHA256"))
end
```

```output
{"kty":"OKP","crv":"Ed25519","x":"11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo"}
511ca497c4d4270b098b1afd5ae4e3b951a5da2c9da6e9c0528f5761883676e7df6e4c0f0e1b5a0a4444f4298b1882dd822fb1133cbd49abfb996c87cd5b8506
true
false
64
true
256
true
```

### `JSON.decode` with `strict: true`

By default `JSON.decode` ignores a key the type does not have, so a misspelt `timout_ms` falls back to its default. With `strict: true` an unknown key is an error with its path. It holds at every level, and `codec.decode(text, strict: true)` takes it too.

```agentica
struct Server
  host: String
  timeout_ms: Int = 1000
end

struct Config
  server: Server
  replicas: List[Server] = []
end

def main() -> Void
  text = "{\"server\": {\"host\": \"a\", \"timout_ms\": 5}}"
  puts(JSON.decode(text, Config).ok?)
  puts(JSON.decode(text, Config, strict: true))
  listed = "{\"server\": {\"host\": \"a\"}, \"replicas\": [{\"host\": \"b\", \"port\": 1}]}"
  puts(JSON.decode(listed, Config, strict: true))
end
```

```output
true
error("server.timout_ms: unknown key", kind: "json.decode")
error("replicas[0].port: unknown key", kind: "json.decode")
```

### `File.sync`

`File.flush` hands the buffer to the operating system, and the data can still be lost in a power cut. `File.sync(handle, timeout_ms)` writes the buffer and waits until the file's data is on the disk (`fdatasync` on Linux, `F_FULLFSYNC` on macOS, `FlushFileBuffers` on Windows). Use it for a journal that must survive. It does not sync the folder, so a file just created may still be missing from it. The `File.flush` docs no longer say it writes to the disk.

The example appends two records, each followed by a sync. It writes `journal.log` in the current folder, so run it in an empty one.

```agentica
def append_record(path: String, record: String) -> Result[Void]
  file = try File.open(path, "append", 1000)
  try File.write(file, record + "\n", 1000)
  try File.sync(file, 5000)
  File.close(file, 1000)
end

def main() -> Void
  for record in ["order 1 paid", "order 2 shipped"]
    puts(append_record("journal.log", record))
  end

  puts(File.read_text("journal.log", 1000).unwrap!.strip.split("\n"))
end
```

```output
ok()
ok()
["order 1 paid", "order 2 shipped"]
```

## Breaking changes

- `std/actor`: a message carries an `Actor.Reply[R]` where it carried a `Channel[R]` for its answer, and `Actor.reply` gives `false` when the caller has ended, so a resource you hand over in the answer stays with the actor. Code that sent requests through `Channel` replies needs that change.

## Also

- `agentica doc DIR [-o OUT]` writes a Markdown page for each module of a folder and an `index.md`.
- `s.each_char` and `s.chars` visit or list the characters of a String.
- A task starts with a small stack that grows as it calls deeper: a pending `Task.monitor` notice takes about 2 KB instead of 14 KB.
- `agentica repl` is faster: an entry after a few hundred `def`s takes about a third of the time.
- A type alias of an `Fn` is accepted as the last parameter after parameters with a default, so a block or `&name` fills it.
- A cancelled read of stdin no longer takes the bytes typed after the cancel, on Linux (a terminal after `su` or `sudo -u`, or no `/proc`) and on Windows.
- `Term.decode` no longer does arithmetic on a null pointer when it closes an empty List.
- `key.sign` and `key.verify` of an EC or Ed25519 key halt with `RUNTIME-CRYPTO-DIGEST` for a digest the key does not sign with.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.42.0), check it against `SHA256SUMS`, unpack it and put its `bin` folder on your `PATH`. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.42.0-linux-x86_64.tar.gz
bin/agentica --version
```

The macOS arm64 archive is not in this release yet: GitHub had no runner for that job, and it will be added later. The archives for Linux x86-64, Linux arm64, macOS x86-64 and Windows x86-64 are there.

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
