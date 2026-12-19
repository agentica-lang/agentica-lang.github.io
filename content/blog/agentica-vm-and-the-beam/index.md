---
title: "The Agentica VM and the BEAM: two memory models, compared"
description: "How the Agentica VM and Erlang's BEAM place, share and collect values, with three measurements, and how the rest of the two VMs compares."
date: 2026-12-19T10:00:00Z
draft: false
tags: [performance, benchmark, vm]
---

The Agentica VM borrows a lot from Erlang: light tasks on one scheduler per core, turns with a step budget, links, monitors, supervisors, shared tables. It does not borrow the memory model. In the BEAM, Erlang's VM, each process has a heap of its own and a message is copied. In Agentica all tasks share one heap and a message is a reference.

That one choice decides what is cheap and what is slow. In short, from the measurements below:

- **Sending is cheaper in Agentica.** A list of 100,000 numbers goes to another task and back in 1.1 µs, against 1.38 ms.
- **Isolation is better in the BEAM.** Next to three tasks with a lot of live data, a 1 ms sleep took 49.7 ms at the 99.9th percentile in Agentica, against 4.1 ms.
- **A waiting task is small in both:** 1.7 KiB in Agentica, 2.9 KiB in the BEAM.

## Where values live

![Two diagrams. In Agentica each task has frames and a young memory, and three tasks share one heap. In the BEAM each process has a stack, a young heap and an old heap, and only large binaries and literals are shared.](heaps.svg)

**Agentica.** A task has its own frames and, once it allocates enough, its own [young memory](/blog/young-memory-in-the-agentica-vm/), where it makes new values by moving a pointer. Every 1 MiB or so, the VM copies what the task can still reach into the shared heap and drops the rest. The shared heap belongs to the [Boehm collector](https://github.com/bdwgc/bdwgc). Young memory has been on by default since Agentica 0.44.0.

**The BEAM.** A process has its own stack and heap, with a [per-process generational copying collector](https://www.erlang.org/doc/apps/erts/garbagecollection.html): a young heap, and an old heap for data that lives on. Two things live outside: binaries over 64 bytes, which are reference counted, and literals, which belong to their module.

Values are immutable in both languages. That is what makes sharing safe in Agentica: no task can change a value that another one reads, so no lock is needed to read it.

## What a message costs

In the BEAM, [all data in a message is copied](https://www.erlang.org/doc/system/eff_guide_processes.html), except those large binaries and literals on the same node. In Agentica, `Channel.send` copies only the part of the value that is still in the sender's young memory, once. After that, any number of tasks get a reference.

The program sends the same list to a second task, which answers with one number:

![Lines on log scales of the round trip time by list length. Agentica stays at 1.1 microseconds. The BEAM goes from 0.8 microseconds with one number to 1.38 milliseconds with 100,000.](send-cost.svg)

| Numbers in the list | Agentica | BEAM |
|--:|--:|--:|
| 1 | 1.07 µs | 0.81 µs |
| 100 | 1.08 µs | 1.42 µs |
| 1,000 | 1.07 µs | 5.36 µs |
| 10,000 | 1.11 µs | 43.9 µs |
| 100,000 | 1.14 µs | 1,380 µs |

With small messages the BEAM is faster. This test also favors Agentica in one way: the list is sent many times, so its one copy into the shared heap does not show. A list made new for each message would pay it each time. And an Erlang program that sends a large binary instead of a list does not copy it either.

## What a collection stops

![A sketch of four schedulers in each system. In Agentica a collection of the shared heap stops all four. In the BEAM a collection of a large heap stops only the process that owns it.](pauses.svg)

This is where the BEAM's choice pays. A process is collected alone, and the others keep running on the other schedulers. In Agentica, emptying a young memory also stops only its task, but a collection of the shared heap stops every thread, and it takes longer the more live data there is.

To see it, one task sleeps 1 ms, 4,000 times, and notes how long each sleep really took. Next to it, three tasks update a map without pause:

![Bars of the 99.9th percentile of a 1 ms sleep. Idle: Agentica 2.8 ms and BEAM 2.7 ms. Three busy tasks with 1,000 entries each: 4.3 and 2.5. With 200,000 entries each: 49.7 and 4.1.](lateness.svg)

| Next to the sleeper | Percentile | Agentica | BEAM |
|---|---|--:|--:|
| Nothing | p50 | 2.1 ms | 2.0 ms |
| | p99.9 | 2.8 ms | 2.7 ms |
| 3 tasks, 1,000 entries each | p50 | 2.1 ms | 2.0 ms |
| | p99.9 | 4.3 ms | 2.5 ms |
| 3 tasks, 200,000 entries each | p50 | 2.1 ms | 2.0 ms |
| | p99.9 | 49.7 ms | 4.1 ms |

With little live data, the two are close. With about 230 MB of live data, the long sleeps in Agentica match its collections. One more run with the collector's trace on had 51 collections that stopped all threads, with a median of 33 ms and a longest of 42 ms, about 12% of the run. The busy tasks also did more in the BEAM: 1.77 million updates a second, against 1.15 million.

So a service that needs steady latency next to gigabytes of live values is a better fit for the BEAM today. In Agentica, keep the live data small, or put it outside the heap, such as in a database.

## What a waiting task takes

We started 1,000 and then 100,000 tasks that wait for a message, and divided the extra resident memory by the extra tasks.

![Bars of the memory of one waiting task: Agentica 1.7 KiB, BEAM 2.9 KiB.](idle-memory.svg)

The BEAM figure fits its documentation: a new process takes 327 words, 2,616 bytes, of which 233 words are its first heap. An Agentica task starts with a small stack and no young memory at all. One that has allocated and then waits can keep more, usually about 64 KiB, until the next collection.

## The rest of the VM

| | Agentica 0.46.0 | Erlang/OTP 29 |
|---|---|---|
| Types | Static, checked before the program runs | Dynamic |
| Scheduling | One scheduler per core, turns of 2,000 steps | One scheduler per core, turns counted in reductions |
| Machine code | JIT for hot functions | JIT for all modules, when they load |
| Messages | Typed [channels](https://www.agentica-lang.com/agentica/library/concurrency/channel/), bounded or not, first in first out | One untyped mailbox per process, with selective receive |
| Links, monitors, trapped exits | [Yes](https://www.agentica-lang.com/agentica/library/concurrency/task/) | Yes |
| Server process | [`std/actor`](https://www.agentica-lang.com/agentica/library/concurrency/actor/), with an inbox of 1,024 messages by default | `gen_server` |
| Supervision | [`std/supervisor`](https://www.agentica-lang.com/agentica/library/concurrency/supervisor/): one for one, children are actors | [Three more strategies](https://www.erlang.org/doc/apps/stdlib/supervisor.html), trees, children added at run time |
| Shared tables | [`ATS`](https://www.agentica-lang.com/agentica/library/concurrency/ats/): typed, reads share the value | [ETS](https://www.erlang.org/doc/apps/stdlib/ets.html): each insert and lookup copies; ordered tables and match queries |
| Nodes | The [`cluster`](https://github.com/agentica-lang/packages/tree/main/cluster) package: named mailboxes, no TLS yet | [Built in](https://www.erlang.org/doc/system/distributed.html): a process id works across nodes |
| Code change in a running system | No | [Yes](https://www.erlang.org/doc/system/code_loading.html) |

Some of these rows follow from the memory model:

- **Tables.** An `ATS.get` gives a reference to the value in the shared heap. An ETS lookup copies the object into the heap of the process, which keeps that heap independent.
- **Backpressure.** With references, a full queue is cheap in memory, but it still grows. A bounded channel makes a fast sender wait.
- **Failure.** A crash ends one task in both. The BEAM can then drop the whole heap of the process, while in Agentica the values wait for the next collection.

Others are a matter of age. OTP has decades of production use, supervision trees, release handling and tools to look inside a running system. Agentica's supervisor is small, and a call to an actor that crashes waits for its timeout, where `gen_server:call` learns of it at once.

## Why not a heap per task

We looked at it in [agentica#1695](https://github.com/agentica-lang/agentica/issues/1695). It would end the pauses that stop every thread, and make each send and each table read cost as much as the size of the value. We kept the shared heap and put the young memory in front of it, so most values die before the shared collector sees them. It took the pauses of the compiler checking itself from 1,321 ms to 423 ms in total ([numbers](/blog/young-memory-in-the-agentica-vm/#the-numbers)).

It does not help a program whose data lives on, as the 200,000 entry case shows. The issue is still open.

## How it was measured

- Agentica 0.46.0, the Linux x86_64 release binary, and Erlang/OTP 29.0.5 with its JIT. Both with their default settings, 8 schedulers.
- A 4-core x86 laptop-class CPU, 12 GB RAM, NVMe, Linux. Nothing else was running on purpose, and the two systems took turns.
- The message test is the median of 5 runs, the other two the median of 3. Each sleep percentile comes from 4,000 sleeps per run, so p99.9 rests on 4 sleeps in each. For the large case the three runs gave 43.2, 49.7 and 61.1 ms in Agentica, and 4.1, 4.1 and 8.6 ms in the BEAM.
- We leave out p99 of that case: about 1 sleep in 100 meets a collection, so p99 falls on the edge, near 30 ms in those runs and 5.8 ms in the traced one.
- These are small programs, one per question. They say how each model behaves, not which VM is faster for your program.

The programs: [send.agc](send.agc) and [send.erl](send.erl), [tick.agc](tick.agc) and [tick.erl](tick.erl), [park.agc](park.agc) and [park.erl](park.erl).
