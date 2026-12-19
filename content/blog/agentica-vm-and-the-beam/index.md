---
title: "The Agentica VM and the BEAM: two memory models, compared"
description: "How the Agentica VM and Erlang's BEAM place, share and collect values, with three measurements, and how the rest of the two VMs compares."
date: 2026-12-19T10:00:00Z
draft: false
tags: [performance, benchmark, vm]
---

The Agentica VM borrows a lot from Erlang: light tasks on one scheduler per logical core, turns with a step budget, links, monitors, supervisors, shared tables. It does not borrow the memory model. In the BEAM, Erlang's VM, each process has a heap of its own and a message is copied. In Agentica all tasks share one heap and a message is a reference.

That one choice decides what is cheap and what is slow. In short, from the measurements below:

- **Sending is cheaper in Agentica.** A list of 100,000 numbers goes to another task, which answers, in 1.3 µs, against 1.54 ms.
- **Isolation is better in the BEAM.** Next to three tasks with a lot of live data, a 1 ms sleep took 44.3 ms at the 99.9th percentile in Agentica, against 4.9 ms.
- **A waiting task is small in both:** about 1.7 KiB in Agentica and 2.9 KiB in the BEAM in our test.

## Where values live

![Two diagrams. In Agentica each task has frames and a young memory, and three tasks share one heap. In the BEAM each process has a stack, a young heap and an old heap, and only large binaries and literals are shared.](heaps.svg)

**Agentica.** A task has its own frames and, once it allocates enough, its own [young memory](/blog/young-memory-in-the-agentica-vm/), where it makes new values by moving a pointer. Every 1 MiB or so, the VM copies what the task can still reach into the shared heap and drops the rest. The shared heap belongs to the [Boehm collector](https://github.com/bdwgc/bdwgc). Young memory has been on by default since Agentica 0.44.0.

**The BEAM.** A process has its own stack and heap, with a [per-process generational copying collector](https://www.erlang.org/doc/apps/erts/garbagecollection.html): a young heap, and an old heap for data that lives on. Two things live outside: binaries over 64 bytes, which are reference counted, and literals, which belong to their module.

Values are immutable in both languages. That is what makes sharing safe in Agentica: no task can change a value that another one reads, so no lock is needed to read it.

## What a message costs

In the BEAM, [all data in a message is copied](https://www.erlang.org/doc/system/eff_guide_processes.html), except those large binaries and literals on the same node. In Agentica, `Channel.send` copies only the part of the value that is still in the sender's young memory, once. After that, any number of tasks get a reference.

The program sends the same list to a second task, which answers with one number:

![Lines on log scales of the round trip time by list length. Agentica stays between 1.1 and 1.3 microseconds. The BEAM goes from 1.0 microseconds with one number to 1.54 milliseconds with 100,000.](send-cost.svg)

| Numbers in the list | Agentica | BEAM |
|--:|--:|--:|
| 1 | 1.25 µs | 1.04 µs |
| 100 | 1.14 µs | 1.60 µs |
| 1,000 | 1.11 µs | 5.82 µs |
| 10,000 | 1.29 µs | 45.1 µs |
| 100,000 | 1.31 µs | 1,536 µs |

With one number the BEAM is a little faster in these programs, where each wait in Agentica also has a timeout. The test favors Agentica in two ways. The same list is sent many times, so its one copy into the shared heap does not show; a list made new for each message pays for the part that is still young. And each language uses its own list: Agentica keeps numbers side by side, while an Erlang list is a chain of cells, which costs more to copy. An Erlang program that sends a large binary instead does not copy it.

## What a collection stops

![A sketch of four schedulers in each system. In Agentica a collection of the shared heap stops all four. In the BEAM a collection of a large heap takes one scheduler and the others go on.](pauses.svg)

This is where the BEAM's choice pays. A process is collected alone: its scheduler is busy with it, and other processes keep running on the other schedulers. Emptying a young memory in Agentica works the same way, but a collection of the shared heap stops every thread, and it takes longer the more live data there is.

To see it, one task sleeps 1 ms, 4,000 times, and notes how long each sleep really took. Next to it, three tasks update a map without pause:

![Bars of the 99.9th percentile of a 1 ms sleep. Idle: Agentica 2.7 ms and BEAM 2.4 ms. Three busy tasks with 1,000 entries each: 5.6 and 2.8. With 200,000 entries each: 44.3 and 4.9.](lateness.svg)

| Next to the sleeper | Percentile | Agentica | BEAM |
|---|---|--:|--:|
| Nothing | p50 | 2.1 ms | 2.0 ms |
| | p99.9 | 2.7 ms | 2.4 ms |
| 3 tasks, 1,000 entries each | p50 | 2.1 ms | 2.0 ms |
| | p99.9 | 5.6 ms | 2.8 ms |
| 3 tasks, 200,000 entries each | p50 | 2.1 ms | 2.0 ms |
| | p99.9 | 44.3 ms | 4.9 ms |
| | Sleeps over 20 ms, of 4,000 | 44 | 0 |

With little live data both stay in single digits. With a lot of it, Agentica has long sleeps that the BEAM does not have at all, and the stops of its collector are the likely cause. One more run with the collector's trace on had 51 sleeps over 20 ms and 64 collections that stopped all threads. The longest stop was 35 ms, and together they took 13.7% of the whole process time, which includes building the maps. The trace does not tie each sleep to one collection, and the longest sleep, 46 ms, is longer than any one stop, so waiting for a turn adds to it.

The busy tasks also did more in the BEAM: 1.74 million updates a second in the large case, against 1.00 million.

So a service that needs steady latency next to a lot of live values is a better fit for the BEAM today. In Agentica, keep the live data small, or put it outside the heap, such as in a database.

## What a waiting task takes

We started 1,000 and then 100,000 tasks that wait for a message with a timeout of 10 minutes, and divided the extra resident memory by the extra tasks. The figure includes the timer, and the list of tasks that the program keeps.

![Bars of the memory of one waiting task: Agentica 1.7 KiB, BEAM 2.9 KiB.](idle-memory.svg)

The BEAM figure fits the example in its [guide](https://www.erlang.org/doc/system/eff_guide_processes.html): a new process takes 327 words, 2,616 bytes, of which 233 words are its first heap and stack. An Agentica task starts with a small stack and no young memory at all. One that has allocated and then waits can keep more, usually about 64 KiB, until the next collection.

## The rest of the VM

| | Agentica 0.46.0 | Erlang/OTP 29 |
|---|---|---|
| Types | Static, checked before the program runs | Dynamic |
| Scheduling | One scheduler per logical core, turns of 2,000 steps | One scheduler per logical core, turns counted in reductions |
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
- **Backpressure.** A queue of references keeps every value in it alive. A channel with a capacity makes a fast sender wait; one without can grow without limit, like an Erlang mailbox.
- **Failure.** In both, a crash ends the task and, through links, the tasks tied to it that do not trap exits. The BEAM can then drop the whole heap of the process, while in Agentica the values that were in the shared heap wait for its next collection.

Others are a matter of age. OTP has decades of production use, supervision trees, release handling and tools to look inside a running system. Agentica's supervisor is small, and a call to an actor that crashes waits for its timeout, where `gen_server:call` learns of it at once.

## Why not a heap per task

We looked at it in [agentica#1695](https://github.com/agentica-lang/agentica/issues/1695). It would end the pauses that stop every thread, but a send would copy what the value holds, and so would a read from a table kept outside those heaps. We kept the shared heap and put the young memory in front of it, so most values die before the shared collector sees them. It took the pauses of the compiler checking itself from 1,321 ms to 423 ms in total ([numbers](/blog/young-memory-in-the-agentica-vm/#the-numbers)).

It does not remove the pauses of a program whose data lives on: the 200,000 entry case ran with it on. The issue is still open.

## How it was measured

- Agentica 0.46.0, the Linux x86_64 release binary, and Erlang/OTP 29.0.5 with its JIT. Both with their default settings, 8 schedulers.
- A 4-core x86 laptop-class CPU, 12 GB RAM, NVMe, Linux. Nothing else was running on purpose, and the two systems took turns.
- The message and sleep tests are the median of 5 runs, the memory test of 3. Each run has 4,000 sleeps, and the p99.9 here is the fourth longest of them. For the large case it went from 43.3 to 52.4 ms in Agentica, and from 3.8 to 5.4 ms in the BEAM. Sleeps over 20 ms went from 41 to 45, and were always 0 in the BEAM.
- The busy tasks do the same updates in both, with each language's own map and strings, so their speed is not only the collector's. The sleeper keeps its times in a list in both; adding one copies a small part of the list in Agentica and makes one cell in Erlang.
- These are small programs, one per question. They say how each model behaves, not which VM is faster for your program.

The programs: [send.agc](https://github.com/agentica-lang/agentica-lang.github.io/blob/main/content/blog/agentica-vm-and-the-beam/send.agc) and [send.erl](https://github.com/agentica-lang/agentica-lang.github.io/blob/main/content/blog/agentica-vm-and-the-beam/send.erl), [tick.agc](https://github.com/agentica-lang/agentica-lang.github.io/blob/main/content/blog/agentica-vm-and-the-beam/tick.agc) and [tick.erl](https://github.com/agentica-lang/agentica-lang.github.io/blob/main/content/blog/agentica-vm-and-the-beam/tick.erl), [park.agc](https://github.com/agentica-lang/agentica-lang.github.io/blob/main/content/blog/agentica-vm-and-the-beam/park.agc) and [park.erl](https://github.com/agentica-lang/agentica-lang.github.io/blob/main/content/blog/agentica-vm-and-the-beam/park.erl).
