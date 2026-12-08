---
title: Agentica 0.42.0-beta.1
description: Agentica 0.42.0-beta.1 adds actor deadlines and replies, task monitor refs, signatures and key agreement in OpenSSL.PKey, and cheaper monitors.
date: 2026-12-08T12:15:46Z
draft: false
tags: [release]
---

Agentica 0.42.0-beta.1 is the first beta of 0.42.0. Try it before the final release, which comes once this beta is tested. The full release is on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.42.0-beta.1), and the full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.42.0-beta.1/CHANGELOG.md#0420-beta1---2026-12-08). This beta has one breaking change, in `std/actor`.

## What is new

### `Actor.Timeout` with a deadline

With `kind: Actor.TimeoutKind.Deadline`, a receive timeout runs when it is due, even while messages keep coming in. The default `Idle` kind counts from the last message, so a busy inbox never lets it run. This example sends 300 messages of 1 ms each. A heartbeat every 20 ms still beats at least 3 times.

```agentica
import Actor from "std/actor"

enum Msg
  Busy(Int)
  Get(Actor.Reply[Int])
end

def handle(beats: Int, msg: Msg) -> Actor.Step[Int]
  case msg
    Msg.Busy(ms) ->
      Task.sleep(ms)
      Actor.continue(beats)
    Msg.Get(reply) ->
      Actor.reply(reply, beats)
      Actor.continue(beats)
  end
end

def every_20_ms(_beats: Int) -> Optional[Int] = some(20)

def beat(beats: Int) -> Actor.Step[Int] = Actor.continue(beats + 1)

def beats(address: Address[Msg]) -> Result[Int] = Actor.call(address, 5000) do |reply| Msg.Get(reply) end

def main() -> Void
  timeout = Actor.Timeout(after_ms: &every_20_ms, handle: &beat, kind: Actor.TimeoutKind.Deadline)
  actor = Actor.start(Actor.Behaviour(init: -> { 0 }, handle: &handle, timeout: some(timeout)))
  for _ in 1..300
    _ = Actor.cast(actor.address, Msg.Busy(1))
  end

  puts(beats(actor.address).unwrap! >= 3)
  puts(Actor.stop(actor, 1000))
end
```

```output
true
ok()
```

### `Actor.Reply` knows the caller is gone

A message now carries an `Actor.Reply[R]` for its answer. When the caller has ended, `Actor.reply` gives `false`, so a resource handed over in the answer stays with the actor. Here the caller gives up after 20 ms, while the actor is still busy with the request.

```agentica
import Actor from "std/actor"

enum Msg
  Slow(Actor.Reply[Int])
end

def handle(count: Int, msg: Msg) -> Actor.Step[Int]
  case msg
    Msg.Slow(reply) ->
      Task.sleep(500)
      puts("reply sent: #{Actor.reply(reply, count)}")
      Actor.continue(count)
  end
end

def main() -> Void
  actor = Actor.start(Actor.Behaviour(init: -> { 7 }, handle: &handle))
  puts(Actor.call(actor.address, 20) do |reply| Msg.Slow(reply) end)
  Task.sleep(600)
  puts(Actor.stop(actor, 1000))
end
```

```output
error("actor: timeout", kind: "channel.timeout")
reply sent: false
ok()
```

### `Actor.give_up`

`Actor.give_up(request)` stops waiting for a request that was sent with `Actor.send`. It gives the answer that is already there. Without one, it gives `actor: timeout`, and a second call gives the same error.

```agentica
import Actor from "std/actor"

enum Msg
  Get(Actor.Reply[Int])
end

def handle(count: Int, msg: Msg) -> Actor.Step[Int]
  case msg
    Msg.Get(reply) ->
      Actor.reply(reply, count)
      Actor.continue(count)
  end
end

def main() -> Void
  actor = Actor.start(Actor.Behaviour(init: -> { 7 }, handle: &handle))
  request = Actor.send(actor.address) do |reply| Msg.Get(reply) end
  Task.sleep(50)
  puts(Actor.give_up(request.unwrap!))
  puts(Actor.give_up(request.unwrap!))
  puts(Actor.stop(actor, 1000))
end
```

```output
ok(7)
error("actor: timeout", kind: "channel.timeout")
ok()
```

### `Task.monitor` returns a `Ref`

`Task.monitor` now returns a `Ref`. `Task.demonitor(ref)` removes that monitor, and it gives `false` when nothing is left to remove. `task.alive?` tells whether a task has not ended yet, and it does not wait.

```agentica
def wait_for(go: Channel[Int]) -> Int = go.recv(5000).unwrap!

def main() -> Void
  downs: Channel[TaskDown] = Channel.new(4)
  go: Channel[Int] = Channel.new(1)
  caller = Task.spawn(&wait_for, go)
  watch = Task.monitor(caller, downs) do |down| down end
  puts(caller.alive?)
  puts(Task.demonitor(watch))
  _ = go.send(1, 1000)
  puts(Task.await(caller))
  puts(downs.empty?)
  puts(Task.demonitor(watch))
end
```

```output
true
true
1
true
false
```

### Smaller monitors

A pending `Task.monitor` notice takes about 2 KB now, down from about 14 KB, because a task starts with a small stack that grows as it calls deeper. On one Linux x86_64 machine, a program that started 20,000 tasks, each sleeping for 300 ms, monitored each one into one channel and received all 20,000 notices. It peaked at 80 to 100 MB of resident memory with 0.42.0-beta.1 and at 460 to 600 MB with 0.41.0 (two runs each). The program is this one; run it with `/usr/bin/time -f "%M KB"` to read the peak:

```agentica
def nap() -> Int
  Task.sleep(300)
  1
end

def main() -> Void
  downs: Channel[TaskDown] = Channel.new(20000)
  for _ in 1..20000
    task = Task.spawn(&nap)
    Task.monitor(task, downs) do |down| down end
  end
  seen = 0
  for _ in 1..20000
    _ = downs.recv(5000).unwrap!
    seen = seen + 1
  end
  puts(seen)
end
```

```output
20000
```

### `OpenSSL.PKey` signatures and key agreement

`OpenSSL.PKey` is a handle to an asymmetric key. It signs with Ed25519, ECDSA P-256 and RSA keys, and it agrees on a secret with X25519 and ECDH P-256 keys. An Ed25519 key signs and checks a message like this:

```agentica
def main() -> Void
  seed = OpenSSL.Digest.hexdecode("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60").unwrap!
  priv = OpenSSL.PKey.new_raw_private_key("Ed25519", seed).unwrap!
  pub = priv.public_key
  _ = IO.inspect(priv)
  sig = priv.sign("hello".bytes)
  puts(sig.size)
  puts(pub.verify(sig, "hello".bytes))
  puts(pub.verify(sig, "world".bytes))
end
```

```output
<OpenSSL.PKey Ed25519 private>
64
true
false
```

Two X25519 keys derive the same shared secret:

```agentica
def main() -> Void
  alice = OpenSSL.PKey.generate_key("X25519").unwrap!
  bob = OpenSSL.PKey.generate_key("X25519").unwrap!
  from_alice = alice.derive(bob.public_key).unwrap!
  from_bob = bob.derive(alice.public_key).unwrap!
  puts(from_alice.size)
  puts(from_alice == from_bob)
end
```

```output
32
true
```

The beta also has ECDSA P-256 signatures, RSA signatures (PKCS#1 v1.5 and PSS), and JWK import and export with ES256 JWS. The [crypto page](https://www.agentica-lang.com/library/text-and-data/crypto/) has their examples.

## Breaking changes

- `std/actor`: a message carries an `Actor.Reply[R]` where it carried a `Channel[R]`, and `Actor.reply` gives `false` when the caller has ended. To migrate, write `Actor.Reply[R]` where a message variant has `Channel[R]` for a reply; the handler code and the `Actor.reply` calls stay the same.

## Also

- `Task.trap_exit(channel) do |down| ... end` sends the end of a linked task as a `TaskDown` message, and `Task.link` and `Task.unlink` link two running tasks.
- `agentica doc DIR` writes a Markdown page for each module of a folder.
- `JSON.decode(source, T, strict: true)` refuses an unknown key and gives its key path.
- `s.each_char` and `s.chars` visit or list the characters of a String.
- `agentica repl` is faster: an entry after a few hundred `def`s takes about a third of the time.
- A cancelled read of stdin no longer takes the bytes typed after the cancel, on Linux and on Windows.
