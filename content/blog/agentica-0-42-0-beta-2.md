---
title: Agentica 0.42.0-beta.2
description: Agentica 0.42.0-beta.2, a pre-release of 0.42.0, with Actor.Reply, Actor.send, await, poll and give_up, and Task.demonitor. Please try it.
date: 2026-12-08T15:25:18Z
draft: false
tags: [release]
---

Agentica 0.42.0-beta.2 is a pre-release of 0.42.0. We ask you to try it on your programs before the final release, which comes once the betas are tested. It has a breaking change in `std/actor`. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.42.0-beta.2/CHANGELOG.md#0420-beta2---2026-12-08), the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.42.0-beta.2), and the [0.42.0-beta.1 post](/blog/agentica-0-42-0-beta-1/) has more examples of what the first beta added. The full post comes with 0.42.0.

## What changes

- A message carries an `Actor.Reply[R]` where it carried a `Channel[R]`. `Actor.send` makes a request, and `Actor.await`, `Actor.poll` and `Actor.give_up` wait for its answer. `Actor.poll` is new in this beta.
- `Actor.Timeout(..., kind: Actor.TimeoutKind.Deadline)` runs a receive timeout when it is due, even while messages keep coming in.
- `Task.monitor` returns a `Ref`, and `Task.demonitor(ref)` removes that monitor.

Here an actor answers a request. `poll(request, 0)` does not wait, so it gives `none` while the actor sleeps and keeps the request open. `await` then waits for the answer, and the request has only one.

```agentica
import Actor from "std/actor"

enum Msg
  Work(Int, Actor.Reply[Int])
end

def handle(state: Int, msg: Msg) -> Actor.Step[Int]
  case msg
    Msg.Work(n, reply) ->
      Task.sleep(100)
      Actor.reply(reply, n * 10)
      Actor.continue(state)
  end
end

def main() -> Void
  actor = Actor.start(Actor.Behaviour(init: -> { 0 }, handle: &handle))
  sent = Actor.send(actor.address) do |reply| Msg.Work(4, reply) end
  request = sent.unwrap!
  puts(Actor.poll(request, 0))
  puts(Actor.await(request, 1000))
  puts(Actor.await(request, 1000))
  puts(Actor.stop(actor, 1000))
end
```

```output
ok(none)
ok(40)
error("actor: timeout", kind: "channel.timeout")
ok()
```

## Breaking changes

- `std/actor`: write `Actor.Reply[R]` where a message variant has a `Channel[R]` for its reply. `Actor.reply` now gives `false` when the caller has ended, so a resource you hand over in the answer stays with the actor.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.42.0-beta.2), check it against `SHA256SUMS`, unpack it and put its `bin` folder on your `PATH`. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.42.0-beta.2-linux-x86_64.tar.gz
bin/agentica --version
```

The macOS arm64 archive is not in this beta yet: GitHub had no runners for that job, and it will be added. The archives for Linux x86-64, Linux arm64, macOS x86-64 and Windows x86-64 are there.

These packages have releases for this beta: [http-client 0.9.0](https://github.com/agentica-lang/packages/releases/tag/http-client-0.9.0), [telemetry 0.3.0](https://github.com/agentica-lang/packages/releases/tag/telemetry-0.3.0), [mcp 0.5.0](https://github.com/agentica-lang/packages/releases/tag/mcp-0.5.0), [bond-channels 0.8.0](https://github.com/agentica-lang/packages/releases/tag/bond-channels-0.8.0), [cluster 0.5.0](https://github.com/agentica-lang/packages/releases/tag/cluster-0.5.0) and [stream 0.2.0](https://github.com/agentica-lang/packages/releases/tag/stream-0.2.0).

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
