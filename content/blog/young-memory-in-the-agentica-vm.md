---
title: Young memory in the Agentica VM, measured
description: The Agentica VM can give each task a young memory, a nursery, in front of the garbage collector. How it works, what it costs, and numbers. Still off by default.
date: 2026-12-10T22:01:00Z
draft: false
tags: [performance, benchmark, vm]
---

Updated 2026-12-11: numbers measured again on Agentica 0.43.0.

The Agentica VM has a new way to place short-lived values: each task gets its own young memory, a *nursery*, and only what lives on goes to the garbage collector. The work was tracked in [agentica#2217](https://github.com/agentica-lang/agentica/issues/2217), now closed. Five PRs from it are merged, and Agentica 0.43.0 shipped with the nursery off by default (`AGENTICA_GC_YOUNG=all` turns it on). The decision on the default moved to 0.44.0 in [agentica#2175](https://github.com/agentica-lang/agentica/issues/2175).

This post explains what the nursery is, how it works, what it costs, what we tried and dropped, and what it measured on the programs of `benchmarks/`, a compiler run and two shapes with many tasks.

## Why

Most values in an Agentica program die young. Values are immutable, so a loop that updates a list, a map or a record makes a new one each time, and the old one is garbage a few steps later. Before the nursery, every value went to libgc (the Boehm collector, bdwgc), and libgc treats all values the same: it does not know which ones are young.

We measured it first ([agentica#1695](https://github.com/agentica-lang/agentica/issues/1695)). A probe, run on one scheduler, recorded each small value a task made and ran a full collection every 128 turns (about 1 MiB for the compiler) to count how many were still alive. These are upper bounds, because libgc marks conservatively. Still alive, by bytes, at that window of 128 turns:

- The `alloc` program of [agentica#2175](https://github.com/agentica-lang/agentica/issues/2175): 0.03%.
- The compiler checking itself: 20.8%.
- The programs of `benchmarks/` it ran (`maps`, `maze-bfs`, `small-values`, `store-clients`, `channel-pingpong`, `lists`, `traveling-salesman`): 0.7 to 15%.

So most of what libgc collected was dead before libgc ever looked at it. Two costs came from that:

- **Collections.** libgc stops all threads to mark. On the compiler checking itself, the baseline of [agentica#1699](https://github.com/agentica-lang/agentica/pull/1699) measured that stop-the-world time at 22.8% of the run, on another machine and build. In this post's own runs (below) it is about 18% with `off` (1321 ms of 7397 ms) and about 6% with `all` (423 ms of 6776 ms); the stop-the-world time comes from the traced runs and the wall time from the timed ones, so the shares are approximate.
- **The allocation lock.** Each small allocation that refills a thread's free list takes libgc's global lock. With several schedulers allocating at once, the threads wait on each other ([agentica#2175](https://github.com/agentica-lang/agentica/issues/2175)).

## How it works

The switch is the environment variable `AGENTICA_GC_YOUNG`: `off` (the default), `all`, or `check` (below). It is an internal setting for now, with no page in the user docs.

**Chunks.** With `all`, the constructors of strings, bytes, ranges, structs, enums, results, closures, list and map nodes and JSON nodes put a value under 4 KiB in the running task's own memory. Once a task has made 32 KiB of such values, it takes a *chunk* from libgc, 32 KiB at first and doubling up to 1 MiB, and fills it by moving a pointer (bump allocation). The lock of libgc is taken once per chunk, not once per small block. Values with no pointers inside (the bytes of a string, for example) go in a chunk of their own, so libgc does not scan them.

**Promotion.** A task runs in turns of 2000 steps. At the start of a turn, once the task has bumped 1 MiB since the last time, the VM *evacuates* it: it copies the young values that the task's frames can still reach into libgc, points the frames at the copies, and lets the task's chunks go. That copy is the promotion. Everything the frames do not reach is dead and is never seen by libgc.

**Escapes.** A value can leave a task in other ways: sent on a channel, put in a shared table, captured by a spawned task, returned as a task's result, and other places listed in `docs/vm/05-values-execution-builtins.md`. Each such place goes through one barrier, `agc_escape`, which copies the young part of the value into libgc first. So an evacuation only has to follow the task's own frames, never other tasks. Values are immutable, so a copy is always safe to share.

**Parked tasks.** A task that waits (on a channel, a sleep, an await, a lock) and has bumped 64 KiB, or holds 256 KiB in chunks, is evacuated before it parks and gives all its chunks back. Without that, 300 tasks that each make about 1 MB and then wait held 616 MB of RSS (resident memory), against 51 MB with `off`, and 73 MB with the park rule and the budget below; those are the numbers of [agentica#2224](https://github.com/agentica-lang/agentica/pull/2224), at 4 schedulers, before reuse. For today's figure see the `waiting 300` row below. A task parked on an I/O job keeps its chunks, because the job may still read them.

**A budget for all tasks.** Parking was not enough: many tasks that still run, each under its 1 MiB mark, held a lot together. So the runtime counts the bytes of the chunks of its tasks. While the sum is over 32 MiB, a task that ends a turn holding its share (the budget divided by the number of tasks) is evacuated too.

**Reuse, one pool per scheduler.** A chunk that a task lets go goes to a pool of the scheduler thread that ran it: up to two chunks of each size and kind, 4 MiB at most. The next task on that scheduler that needs a chunk takes it from there before it asks libgc. Only that thread touches its pool, so there is no lock. A chunk with pointers is cleared when it goes in. A scheduler that has no work empties its pool. With reuse, a task that allocates in a loop keeps getting the same chunks back, and libgc sees only what survives.

**`--max-heap`.** A collection cannot free a chunk that sits in a pool. So when a run has a heap limit and three quarters of it are in use, a scheduler that lets a chunk go empties its pool and keeps none. The test suite has programs that must pass under a limit with `all` (300 waiting tasks under `--max-heap 128m`, eight churning tasks next to 300,000 live strings under `--max-heap 64m`).

**A check mode.** A missed root or a missed escape is the bug class of this design: a value that points into a chunk that was let go and then reused. `AGENTICA_GC_YOUNG=check` (Linux and macOS) proves the rules instead of trusting them. Its chunks are memory mappings outside libgc. When a task lets them go, their pages become a mapping with no access, so any later read faults and prints which task let the chunk go and which one read it. Its mappings count against `--max-heap` like the heap. The GC stress build, which evacuates at every turn that follows one that allocated and at each park, runs the golden tests in this mode, and a weekly job runs the VM test modules in it.

## What it costs

- **Copies.** Each promoted value is copied once. For a program whose values mostly live on (a large live set), that is extra work: see `live-set` below, which is slower with `all`.
- **Memory.** A task holds up to about 1 MiB of chunks before it is evacuated, and each scheduler keeps up to 4 MiB in its pool. Programs with many tasks take more memory than with `off` (below).
- **Code.** Each escape site needs its barrier, and each *stepper* (the C state of a block that runs across turns: a `Lazy` terminal, `File.each_line`, `Task.map`, regex blocks, `Profile.measure`, the FFI callbacks and others) needs a hook that gives its values to the evacuation ([agentica#2219](https://github.com/agentica-lang/agentica/pull/2219)).
- **A known gap.** A task parked under both marks keeps its chunks, usually about 64 KiB. In a test program of [agentica#2224](https://github.com/agentica-lang/agentica/pull/2224) (not the `waiting` program below), 3000 such tasks held 320 MB of RSS, against 42 MB with `off`. That is the figure of #2224, before reuse; we did not measure it again. In 0.43.0 (#2233), a collection sweeps the chunks of parked tasks too, though between collections the marks still bound what they hold.

## What was tried and dropped

- **A barrier on stores to globals.** The plan had a part 4 for it. Its premise was wrong: only the entry that sets the module constants runs without chunks, and `main` gets chunks from its first turn. A program with two module constants evacuates 23 times with `all`; the compiler checking itself, 2304 times. A test now keeps that rule from widening without notice.
- **A source check for missing escapes.** A pattern over the C sources for "a store into a shared object" would have been a long reviewed list with little behind it. The weekly check-mode run finds a missed escape where it happens.
- **An index for letting a chunk go in check mode.** It was written and measured, and nothing got faster: the time goes to `mmap`, not the search. It was taken out ([agentica#2226](https://github.com/agentica-lang/agentica/pull/2226)).
- **Lowering libgc's heap bound by the check mode's mappings.** It wrote libgc's setting without its lock, and could end a JSON parse in `off` that passes today. Dropped; the limit is approximate in check mode, and the docs say so.
- **A 2 MiB pool.** It lost the speed of reuse: a task needs a 1 MiB chunk of each kind back. The pool budget is 4 MiB ([agentica#2227](https://github.com/agentica-lang/agentica/pull/2227)).

## Where it stands

Merged into `master`:

- [#2219](https://github.com/agentica-lang/agentica/pull/2219): evacuations follow the state of steppers.
- [#2224](https://github.com/agentica-lang/agentica/pull/2224): a task that waits gives its chunks back, and all tasks share a budget.
- [#2226](https://github.com/agentica-lang/agentica/pull/2226): the check mode's mappings count against `--max-heap`, and the weekly sweep runs the VM test modules in check mode.
- [#2227](https://github.com/agentica-lang/agentica/pull/2227): chunk reuse, the per-scheduler pools.
- [#2233](https://github.com/agentica-lang/agentica/pull/2233): part 6, tuning of the young chunks (young chunks are left out of libgc's live-data estimate, and collections sweep the chunks of parked tasks).

Agentica 0.43.0 shipped with the nursery off by default (`AGENTICA_GC_YOUNG=all` to try it). [agentica#2217](https://github.com/agentica-lang/agentica/issues/2217) is now closed, and the decision on the default moved to 0.44.0 in [agentica#2175](https://github.com/agentica-lang/agentica/issues/2175). Its gates, all measured with `off` against `all`:

| Gate | Passes when |
|---|---|
| Allocation under threads | The `alloc` program of #2175: one task at most 3% slower than `off`; 4 and 8 tasks within 15% of as many processes |
| Throughput | An HTTP server under fixed load: requests per second not more than 2% lower, p99 not higher; `channel-pingpong` within 3% |
| Collector work | The compiler checking itself: stop-the-world time at least 50% lower; instructions at most 3% more |
| Memory | No unbounded growth in a long run, every `--max-heap` test passes with `all`, and no common shape above about 2x the RSS of `off` |
| No missed root | Check mode over the goldens (1 and 4 schedulers, release and GC stress builds, with the JIT), the VM test modules, `tests/std`, the examples and the compiler: no fault, same output as `off` |
| Threads | ThreadSanitizer runs clean with `all` |
| The suite | The full test suites green with `all` as the default on Linux, macOS and Windows |

The memory gate first said "at most 10% or 16 MB over `off`". The Agentica maintainer relaxed it to the form above: more memory is acceptable for the speed, as long as it stays bounded. One shape is exempt: thousands of parked tasks next to a ping-pong are tracked but do not gate.

## The numbers

We ran the released Agentica 0.43.0 binary on each program with `off` and `all`.

- **Built**: the Agentica 0.43.0 release binary (Linux x86_64 archive), which links libgc 8.2.12 statically with the spin hint of the last section.
- A 4-core x86 laptop-class CPU, 12 GB RAM, NVMe, Linux. 8 schedulers (the default, one per logical core). The machine was kept quiet for the run.
- Each program compiled once to bytecode and run with `agentica run`. 5 timed runs per mode, the modes interleaved; the tables show the median and, in brackets, the fastest and slowest run. Peak RSS (resident memory, from `/usr/bin/time`) is the median of the same runs. Ratios use the unrounded medians. Collections and stop-the-world time are the median of 3 more runs with the `gc` trace on.
- `self-check` is `agentica --no-cache check compiler/front_end.agc`: the compiler checks itself, and the compiler runs with the same setting. `waiting N` is N tasks that each make about 1 MB of strings and then wait on a channel (the `WAITING_TASKS` program of `tests/test_vm_multicore.py`). The rest are `benchmarks/programs` at size 1.

Wall time in ms (lower is better):

| Program | off | all | all / off |
|---|--:|--:|--:|
| `self-check` | 7397 (7377–8068) | 6776 (6696–7033) | 0.92 |
| `ats-int-readers` | 52 (48–56) | 46 (43–55) | 0.88 |
| `ats-writers` | 115 (110–120) | 116 (112–120) | 1.01 |
| `bytes` | 238 (226–263) | 221 (213–226) | 0.93 |
| `channel-pingpong` | 121 (115–132) | 112 (110–119) | 0.93 |
| `deadline-pingpong` | 64 (61–65) | 61 (60–70) | 0.94 |
| `line-scan` | 412 (391–433) | 452 (379–492) | 1.10 |
| `list-build` | 36 (33–39) | 21 (19–27) | 0.57 |
| `list-bulk` | 72 (69–72) | 90 (81–105) | 1.25 |
| `live-set` | 1006 (983–1058) | 1278 (1233–1291) | 1.27 |
| `logger-disabled` | 246 (240–279) | 244 (242–250) | 0.99 |
| `maps` | 51 (51–56) | 24 (21–26) | 0.47 |
| `maze-bfs` | 35 (35–50) | 21 (20–22) | 0.58 |
| `parallel-alloc` | 224 (201–233) | 172 (165–184) | 0.77 |
| `print-lines` | 106 (93–108) | 101 (96–113) | 0.95 |
| `read-lines` | 507 (420–585) | 434 (403–451) | 0.86 |
| `regex` | 75 (72–85) | 62 (61–67) | 0.82 |
| `resp-scan` | 386 (382–396) | 376 (366–427) | 0.97 |
| `sleepers` | 67 (66–72) | 69 (67–73) | 1.02 |
| `small-values` | 61 (57–64) | 38 (38–45) | 0.63 |
| `store-clients` | 107 (105–114) | 114 (109–125) | 1.07 |
| `waiting 300` | 316 (315–320) | 325 (319–327) | 1.03 |
| `waiting 3000` | 2659 (2470–2737) | 1463 (1445–1510) | 0.55 |

Peak RSS, libgc collections and total stop-the-world time:

| Program | RSS MB off / all | collections off / all | stop-the-world ms off / all |
|---|--:|--:|--:|
| `self-check` | 544 / 480 | 16 / 11 | 1320.7 / 423.2 |
| `ats-int-readers` | 40 / 31 | 1 / 0 | 0.3 / 0.0 |
| `ats-writers` | 10 / 10 | 0 / 0 | 0.0 / 0.0 |
| `bytes` | 50 / 45 | 2 / 1 | 0.7 / 0.3 |
| `channel-pingpong` | 19 / 6 | 0 / 0 | 0.0 / 0.0 |
| `deadline-pingpong` | 12 / 6 | 0 / 0 | 0.0 / 0.0 |
| `line-scan` | 59 / 66 | 3 / 3 | 5.4 / 3.4 |
| `list-build` | 33 / 16 | 0 / 0 | 0.0 / 0.0 |
| `list-bulk` | 44 / 60 | 2 / 2 | 1.1 / 2.8 |
| `live-set` | 127 / 200 | 16 / 14 | 150.8 / 105.9 |
| `logger-disabled` | 6 / 6 | 0 / 0 | 0.0 / 0.0 |
| `maps` | 40 / 13 | 1 / 0 | 0.3 / 0.0 |
| `maze-bfs` | 28 / 13 | 0 / 0 | 0.0 / 0.0 |
| `parallel-alloc` | 40 / 38 | 14 / 1 | 4.4 / 0.8 |
| `print-lines` | 34 / 30 | 0 / 0 | 0.0 / 0.0 |
| `read-lines` | 40 / 37 | 5 / 0 | 1.9 / 0.0 |
| `regex` | 40 / 25 | 0 / 0 | 0.0 / 0.0 |
| `resp-scan` | 40 / 37 | 3 / 4 | 1.1 / 1.5 |
| `sleepers` | 16 / 16 | 0 / 0 | 0.0 / 0.0 |
| `small-values` | 33 / 15 | 0 / 0 | 0.0 / 0.0 |
| `store-clients` | 15 / 35 | 0 / 0 | 0.0 / 0.0 |
| `waiting 300` | 40 / 63 | 18 / 32 | 8.6 / 15.4 |
| `waiting 3000` | 40 / 80 | 217 / 50 | 245.0 / 69.8 |

The other 12 programs of `benchmarks/programs` run in under 40 ms with no collection in either mode, and their times and RSS were within 11 ms and 8 MB of each other.

What we read in them:

- **Collector work on the compiler.** Checking itself, the compiler collects 11 times instead of 16, and its stop-the-world time falls from 1320.7 ms to 423.2 ms (68% less), for 8% less wall time (6776 against 7397 ms) and 12% less RSS (480 against 544 MB). That clears the 50% stop-the-world half of the collector-work gate; we did not count instructions, the other half.
- **Allocation-heavy programs gain most.** `maps`, `list-build`, `maze-bfs`, `small-values` and `parallel-alloc` (four tasks allocating on several schedulers, the shape of #2175) take 23 to 53% less time, and all but `parallel-alloc` take half the memory or less.
- **Many tasks cost memory, though tuning cut it.** After #2233, `waiting 300` takes 1.57 times the RSS of `off` (63 against 40 MB) and `waiting 3000` takes 1.98 times (80 against 40 MB), both under the 2x memory gate. `waiting 3000` is also 45% faster with `all`: 50 collections instead of 217, and 69.8 ms of stop-the-world time instead of 245.0 ms. `store-clients` still takes 2.35 times the RSS of `off` (35 against 15 MB), with zero collections in either mode, which stays above the 2x gate; whether that shape counts as common is part of the 0.44.0 decision.
- **A large live set costs time.** `live-set` keeps 200,000 entries alive while it replaces values: with `all` it copies what survives and is 27% slower (1278 against 1006 ms), with 1.57 times the RSS (200 against 127 MB). `list-bulk` is 25% slower (90 against 72 ms; the ranges 69–72 and 81–105 ms do not overlap, though the program is short). `line-scan` was 10% slower by median (452 against 412 ms), with overlapping ranges (391–433 and 379–492 ms). These remain the cases for 0.44.0 (#2175) to weigh.
- **Short programs.** Programs under 100 ms still vary by several ms between runs (for example, `regex` at 72–85 ms with `off` and 61–67 ms with `all`, or `line-scan` at 379–492 ms with `all`), so read small differences on short runs with that spread in mind.

What we did not measure: the `alloc` program of #2175 at 1, 4 and 8 tasks against as many processes, the HTTP server under load, instruction counts and the check-mode runs. Those are for the 0.44.0 decision in #2175.

## Run it yourself

Download the Linux x86-64 archive and `SHA256SUMS` from the [0.43.0 release page](https://github.com/agentica-lang/agentica/releases/tag/0.43.0), check the archive, unpack it, and run against a checkout of the `0.43.0` tag:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.43.0-linux-x86_64.tar.gz

git clone --branch 0.43.0 --depth 1 https://github.com/agentica-lang/agentica && cd agentica
../agentica-0.43.0-linux-x86_64/bin/agentica compile benchmarks/programs/maps.agc -o maps.agcb
for mode in off all; do
  AGENTICA_GC_YOUNG=$mode /usr/bin/time -f "$mode: %e s, %M KB" ../agentica-0.43.0-linux-x86_64/bin/agentica run -- maps.agcb > /dev/null
  AGENTICA_GC_YOUNG=$mode AGENTICA_VM_TRACE=gc AGENTICA_VM_TRACE_FILE=gc-$mode.trace \
    ../agentica-0.43.0-linux-x86_64/bin/agentica run -- maps.agcb > /dev/null
  grep ' pauses ' gc-$mode.trace     # total_us is the stop-the-world time, count the collections
done

AGENTICA_GC_YOUNG=all /usr/bin/time -f "%e s, %M KB" ../agentica-0.43.0-linux-x86_64/bin/agentica --no-cache check compiler/front_end.agc
```

Run each mode several times, in turns, on a quiet machine.

## A finding upstream in libgc

Working on [#2175](https://github.com/agentica-lang/agentica/issues/2175), before the nursery, we found why tasks that allocate on several schedulers waited so long on libgc's allocation lock. libgc's `GC_pause()` is meant to spin a little between attempts to take the lock. Its loop body emits no instruction, so clang removes the loop (gcc keeps a short one), and a contended wait goes almost at once to a futex sleep and a wake-up. We reported it as [bdwgc#1021](https://github.com/bdwgc/bdwgc/issues/1021). The numbers in that issue come from a clang build of libgc on a 4-core x86-64 machine, with each thread allocating about 13.5M small objects. At 4 threads: wall time 1.78 s without a CPU spin hint and 1.20 s with one, and system time 1.09 s and 0.11 s. 4 separate processes took 0.78 s, so the hint helps but does not remove the cost of the lock.

We sent [bdwgc#1023](https://github.com/bdwgc/bdwgc/pull/1023), which adds a spin hint in `GC_pause()` (`pause` on x86, `isb` on aarch64). On 10 December 2026 libgc's maintainer replied that they would polish and commit a fix, and we are grateful for the quick answer. At the time of writing the issue and our PR are open, and the PR is there for them to use or replace. Until then, the Linux and macOS release binaries of Agentica compile libgc with the same hint in a small wrapper (since 0.42.1); a source build that links the system libgc does not have it. Both `off` and `all` in the tables above have the hint. The nursery attacks the same lock from the other side: with chunks, a task takes it once per chunk instead of once per small block.

## Links

- [agentica#2217](https://github.com/agentica-lang/agentica/issues/2217), the plan of this work and its gates
- [agentica#1695](https://github.com/agentica-lang/agentica/issues/1695), the memory model and the survival numbers
- [agentica#2175](https://github.com/agentica-lang/agentica/issues/2175), allocation across schedulers
- [bdwgc#1021](https://github.com/bdwgc/bdwgc/issues/1021) and [bdwgc#1023](https://github.com/bdwgc/bdwgc/pull/1023)
