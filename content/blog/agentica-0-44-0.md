---
title: Agentica 0.44.0
description: Agentica 0.44.0 adds host modules for host VMs, turns young memory on by default, and fixes a loader hang on crafted bytecode.
date: 2026-12-14T07:08:55Z
draft: false
tags: [release]
---

Agentica 0.44.0 is out. It gathers its [alpha](https://github.com/agentica-lang/agentica/releases/tag/0.44.0-alpha.1) and [beta](https://github.com/agentica-lang/agentica/releases/tag/0.44.0-beta.1) and has no breaking changes. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.44.0/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.44.0).

## What is new

### Host modules

A program can now declare, check and compile calls to the functions of a `host module`. A host VM (for example an embedded board runtime) provides those functions; the program is checked on any machine before it runs on the target. A `host module` holds typed, bodyless `def`s and opaque `resource` handles. The [module grammar](https://github.com/agentica-lang/agentica/blob/0.44.0/docs/grammar/05b-modules.md) lists every rule, including which types may cross to the host.

Save this as `serial.agc`:

```agentica
host module Serial
  resource Port


  def open(port: Int, baud: Int) -> Result[Port]
  def write(port: Port, data: Bytes) -> Result[Int]
  def close(port: Port) -> Void
end

def main() -> Void
  case Serial.open(0, 115200)
    ok(port) ->
      _ = Serial.write(port, "hi".bytes)
      Serial.close(port)
    error(_) -> nil
  end
end
```

Check it and compile it:

```sh
agentica check serial.agc
agentica compile serial.agc -o serial.agcb
```

```output
check ok
```

Each call compiles to a VM builtin call named `<Module>.<fn>` with its arity. The stock `agentica` VM has no `Serial` builtins, so it refuses the bytecode when it loads it, before running anything, with exit `2`:

```sh
agentica run -- serial.agcb
echo "exit $?"
```

```output
agentica run: invalid bytecode: unknown builtin: Serial.open/2
exit 2
```

Running `agentica serial.agc` directly gives the same message and exit code. A host VM that provides `Serial.open/2` and the other two builtins loads the same file. A program that declares a `host module` but never calls its functions runs normally.

### Young memory on by default

Each task has its own young memory, a nursery, in front of the garbage collector, and only the values that live on go to the collector. [An earlier post](/blog/young-memory-in-the-agentica-vm/) explains how it works. In 0.43.0 it was off by default; since 0.44.0-beta.1 it is on, so every program gets it with no change. You do not need to do anything.

If you want the old behaviour, for example to compare a program of yours, set `AGENTICA_GC_YOUNG=off`:

```sh
agentica sum.agc
AGENTICA_GC_YOUNG=off agentica sum.agc
```

Both runs print the same result, because the setting changes where values live and not what the program does. The program, `sum.agc`:

```agentica
def work(i: Int) -> Int
  total = 0
  for n in 1..200000
    total = total + n * i
  end
  total
end

def main() -> Void
  tasks = (1..8).map do |i| Task.spawn(&work, i) end
  sums = tasks.map do |t| Task.await(t) end
  puts(sums.sum().to_s)
end
```

```output
720003600000
720003600000
```

The changelog reports two numbers for this change. Eight allocating tasks finished 48% sooner across schedulers, with HTTP server memory still around 40 MB. In the alpha, a fix for tasks that wait on I/O (a socket read, a keep-alive HTTP connection, a file or process job): with `AGENTICA_GC_YOUNG=all`, an HTTP server with 64 keep-alive clients peaks at about 40 MB instead of about 280 MB, because such a task no longer keeps its young memory while it waits. These are the changelog's figures, not new measurements.

## Also

- A crafted `.agcb` with many field defaults and struct instances no longer makes the loader hang ([#2231](https://github.com/agentica-lang/agentica/issues/2231)).

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.44.0), check it against `SHA256SUMS`, unpack it and put the `bin` folder of the unpacked `agentica-0.44.0-<platform>` folder on your `PATH`. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.44.0-linux-x86_64.tar.gz
agentica-0.44.0-linux-x86_64/bin/agentica --version
```

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
