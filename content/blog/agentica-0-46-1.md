---
title: Agentica 0.46.1
description: Agentica 0.46.1 makes a call to an actor end at once with actor gone when the actor ends without answering.
date: 2026-12-19T22:06:25Z
draft: false
tags: [release]
---

Agentica 0.46.1 is out. It makes one change, to calls to actors, and breaks no signature. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.46.1/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.46.1).

## What is fixed

### A call to an actor that ends

`Actor.call` sends a message to an actor and waits for the answer. When the actor crashed or stopped without answering, the caller used to wait for its whole timeout. Now it gets `actor: gone` at once:

```agentica
import Actor from "std/actor"

enum Msg
  Get(Actor.Reply[Int])
end

def main() -> Void
  actor = Actor.start(Actor.Behaviour(init: -> { 0 }, handle: ->(count: Int, _: Msg) { Actor.done(count) }))

  answer = Actor.call(actor.address, 5000) do |reply| Msg.Get(reply) end
  puts(answer)
end
```

```output
error("actor: gone", kind: "actor.gone")
```

`Actor.await`, `Actor.poll` and `Actor.give_up` do the same. The two errors of a missing actor mean different things:

- `address: gone`: the message was not delivered.
- `actor: gone`: the message was delivered, and the actor ended without answering. It may have handled the message.

If your program checks for `actor: timeout` to notice a dead actor, check for the kind `actor.gone` too.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.46.1), check it against `SHA256SUMS`, unpack it and put the `bin` folder of the unpacked `agentica-0.46.1-<platform>` folder on your `PATH`. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.46.1-linux-x86_64.tar.gz
agentica-0.46.1-linux-x86_64/bin/agentica --version
```

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
