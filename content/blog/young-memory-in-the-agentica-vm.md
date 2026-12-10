---
title: Young memory in the Agentica VM, measured
description: The Agentica VM can give each task a young memory, a nursery, in front of the garbage collector. How it works, what it costs, and numbers. Still off by default.
date: 2026-12-10T22:01:00Z
draft: false
tags: [performance, benchmark, vm]
---

The Agentica VM has a new way to place short-lived values: each task gets its own young memory, a *nursery*, and only what lives on goes to the garbage collector. The work is tracked in [agentica#2217](https://github.com/agentica-lang/agentica/issues/2217). Four of its parts are merged into `master`. The switch that turns it on by default is not: that decision is still open, and the nursery is off unless you ask for it.

This post explains what the nursery is, how it works, what it costs, what we tried and dropped, and what it measured on the programs of `benchmarks/`, a compiler run and two shapes with many tasks.

## Why

Most values in an Agentica program die young. Values are immutable, so a loop that updates a list, a map or a record makes a new one each time, and the old one is garbage a few steps later. Before the nursery, every value went to libgc (the Boehm collector, bdwgc), and libgc treats all values the same: it does not know which ones are young.

We measured it first ([agentica#1695](https://github.com/agentica-lang/agentica/issues/1695)). A probe, run on one scheduler, recorded each small value a task made and ran a full collection every 128 turns (about 1 MiB for the compiler) to count how many were still alive. These are upper bounds, because libgc marks conservatively. Still alive, by bytes, at that window of 128 turns:

- The `alloc` program of [agentica#2175](https://github.com/agentica-lang/agentica/issues/2175): 0.03%.
- The compiler checking itself: 20.8%.
- The programs of `benchmarks/` it ran (`maps`, `maze-bfs`, `small-values`, `store-clients`, `channel-pingpong`, `lists`, `traveling-salesman`): 0.7 to 15%.

So most of what libgc collected was dead before libgc ever looked at it. Two costs came from that:

- **Collections.** libgc stops all threads to mark. On the compiler checking itself, the baseline of [agentica#1699](https://github.com/agentica-lang/agentica/pull/1699) measured that stop-the-world time at 22.8% of the run, on another machine and build. In this post's own runs (below) it is about 14% with `off` (1017 ms of 7428 ms) and about 6% with `all` (378 ms of 6641 ms); the stop-the-world time comes from the traced runs and the wall time from the timed ones, so the shares are approximate.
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
- **A known gap.** A task parked under both marks keeps its chunks, usually about 64 KiB. In a test program of [agentica#2224](https://github.com/agentica-lang/agentica/pull/2224) (not the `waiting` program below), 3000 such tasks held 320 MB of RSS, against 42 MB with `off`. That is the figure of #2224, before reuse; we did not measure it again.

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

Open: the last part, tuning and the decision to turn the nursery on by default. It has gates, all measured with `off` against `all`:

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

We built `master` before and after chunk reuse and ran each program with `off` and `all`.

- **off** and **all**: built at [`f7c8277`](https://github.com/agentica-lang/agentica/commit/f7c8277ef36110aacfdf3414884711090eb1b5ff), the head of #2227, which `master` merged as `fe3840f` (the difference from `f7c8277` is the docs, code comments and docs test of #2228, which came in before the merge, and no change to what the VM does).
- **all, before reuse** (the "before" columns): built at [`b75c598`](https://github.com/agentica-lang/agentica/commit/b75c598f9), `master` just before #2227.
- `make AGENTICA_GC=vendored`: libgc 8.2.12 linked statically, as the release binaries do, so both builds carry the spin hint of the last section. System OpenSSL and zlib.
- A 4-core x86 laptop-class CPU, 12 GB RAM, NVMe, Linux. 8 schedulers (the default, one per logical core). The machine was otherwise idle, but see the noise note below.
- Each program compiled once to bytecode and run with `agentica run`. 5 timed runs per mode, the modes interleaved; the tables show the median and, in brackets, the fastest and slowest run. Peak RSS (resident memory, from `/usr/bin/time`) is the median of the same runs. Ratios use the unrounded medians. Collections and stop-the-world time are the median of 3 more runs with the `gc` trace on.
- `self-check` is `agentica --no-cache check compiler/front_end.agc`: the compiler checks itself, and the compiler runs with the same setting. `waiting N` is N tasks that each make about 1 MB of strings and then wait on a channel (the `WAITING_TASKS` program of `tests/test_vm_multicore.py`). The rest are `benchmarks/programs` at size 1.

Wall time in ms (lower is better):

| Program | off | all, before reuse | all | all / off |
|---|--:|--:|--:|--:|
| `self-check` | 7428 (7220–9265) | 7975 (7681–9692) | 6641 (6556–6644) | 0.89 |
| `ats-int-readers` | 52 (50–65) | 51 (50–53) | 47 (45–53) | 0.91 |
| `ats-writers` | 116 (113–119) | 127 (119–132) | 117 (116–128) | 1.00 |
| `bytes` | 224 (212–244) | 219 (212–237) | 210 (209–217) | 0.94 |
| `channel-pingpong` | 99 (98–102) | 115 (113–119) | 102 (99–108) | 1.03 |
| `deadline-pingpong` | 54 (53–70) | 60 (59–63) | 54 (54–59) | 1.01 |
| `line-scan` | 412 (407–425) | 440 (368–521) | 376 (351–394) | 0.91 |
| `list-build` | 36 (35–42) | 38 (36–41) | 20 (18–20) | 0.55 |
| `list-bulk` | 69 (68–72) | 92 (87–107) | 83 (78–93) | 1.21 |
| `live-set` | 994 (953–1146) | 1414 (1390–1435) | 1288 (1256–1603) | 1.30 |
| `logger-disabled` | 240 (216–261) | 306 (294–316) | 243 (240–260) | 1.01 |
| `maps` | 57 (52–64) | 51 (46–60) | 27 (26–31) | 0.47 |
| `maze-bfs` | 45 (38–51) | 53 (45–80) | 27 (24–36) | 0.61 |
| `parallel-alloc` | 260 (251–268) | 247 (230–259) | 202 (174–209) | 0.78 |
| `print-lines` | 157 (153–190) | 144 (137–154) | 139 (132–142) | 0.88 |
| `read-lines` | 525 (517–575) | 506 (486–523) | 464 (448–487) | 0.88 |
| `regex` | 90 (84–105) | 92 (86–120) | 77 (72–90) | 0.85 |
| `resp-scan` | 444 (384–498) | 463 (446–474) | 469 (382–490) | 1.06 |
| `sleepers` | 69 (67–71) | 69 (68–78) | 72 (67–74) | 1.04 |
| `small-values` | 57 (56–62) | 57 (56–65) | 44 (41–45) | 0.77 |
| `store-clients` | 109 (100–116) | 118 (113–125) | 118 (111–125) | 1.08 |
| `waiting 300` | 326 (317–374) | 328 (327–331) | 333 (328–347) | 1.02 |
| `waiting 3000` | 3120 (2773–3182) | 1778 (1758–2332) | 1332 (1311–1631) | 0.43 |

Peak RSS, libgc collections and total stop-the-world time:

| Program | RSS MB off / before / all | collections off / before / all | stop-the-world ms off / before / all |
|---|--:|--:|--:|
| `self-check` | 547 / 504 / 461 | 15 / 24 / 11 | 1017.4 / 1305.6 / 378.0 |
| `ats-int-readers` | 41 / 39 / 31 | 1 / 2 / 0 | 0.4 / 1.8 / 0.0 |
| `ats-writers` | 11 / 11 / 11 | 0 / 0 / 0 | 0.0 / 0.0 / 0.0 |
| `bytes` | 51 / 48 / 46 | 2 / 3 / 1 | 0.8 / 1.5 / 0.3 |
| `channel-pingpong` | 20 / 25 / 8 | 0 / 0 / 0 | 0.0 / 0.0 / 0.0 |
| `deadline-pingpong` | 13 / 16 / 7 | 0 / 0 / 0 | 0.0 / 0.0 / 0.0 |
| `line-scan` | 60 / 72 / 63 | 3 / 5 / 4 | 4.9 / 7.9 / 4.7 |
| `list-build` | 33 / 39 / 17 | 0 / 1 / 0 | 0.0 / 0.4 / 0.0 |
| `list-bulk` | 45 / 67 / 59 | 2 / 2 / 2 | 1.2 / 2.2 / 2.4 |
| `live-set` | 128 / 176 / 201 | 16 / 27 / 11 | 111.1 / 180.5 / 74.0 |
| `logger-disabled` | 7 / 7 / 6 | 0 / 0 / 0 | 0.0 / 0.0 / 0.0 |
| `maps` | 41 / 38 / 14 | 1 / 2 / 0 | 0.5 / 1.4 / 0.0 |
| `maze-bfs` | 29 / 38 / 14 | 0 / 1 / 0 | 0.0 / 0.6 / 0.0 |
| `parallel-alloc` | 41 / 105 / 38 | 14 / 22 / 1 | 6.7 / 15.5 / 0.9 |
| `print-lines` | 37 / 34 / 29 | 0 / 0 / 0 | 0.0 / 0.0 / 0.0 |
| `read-lines` | 41 / 46 / 23 | 5 / 11 / 1 | 2.5 / 4.1 / 0.4 |
| `regex` | 40 / 39 / 25 | 0 / 1 / 0 | 0.0 / 0.4 / 0.0 |
| `resp-scan` | 41 / 37 / 38 | 3 / 7 / 4 | 1.0 / 2.5 / 1.9 |
| `sleepers` | 17 / 17 / 16 | 0 / 0 / 0 | 0.0 / 0.0 / 0.0 |
| `small-values` | 32 / 38 / 17 | 0 / 1 / 0 | 0.0 / 0.4 / 0.0 |
| `store-clients` | 16 / 39 / 36 | 0 / 0 / 0 | 0.0 / 0.0 / 0.0 |
| `waiting 300` | 41 / 120 / 125 | 18 / 17 / 6 | 13.2 / 9.0 / 5.9 |
| `waiting 3000` | 41 / 139 / 155 | 217 / 148 / 11 | 225.1 / 198.6 / 12.8 |

The other 12 programs of `benchmarks/programs` run in under 40 ms with no collection in any mode, and their times and RSS were within a few ms and MB of each other.

What we read in them:

- **Reuse is what makes the nursery pay.** Without it, `all` asked libgc for a new chunk per 32 KiB to 1 MiB, so libgc collected as often as with `off` or more, and most programs were slower or took more memory. With it, the compiler checking itself collects 11 times instead of 15, and its stop-the-world time falls from 1017 ms to 378 ms (63% less), for 11% less wall time and 16% less RSS. The gate asks for 50% less stop-the-world time; we did not count instructions, the other half of that gate.
- **Allocation-heavy programs gain most.** `maps`, `list-build`, `maze-bfs`, `small-values` and `parallel-alloc` (four tasks allocating on several schedulers, the shape of #2175) take 22 to 53% less time, and all but `parallel-alloc` take about half the memory or less.
- **Many tasks cost memory.** `waiting 300` takes 3.04 times the RSS of `off` (125 MB against 41 MB), `waiting 3000` 3.78 times (155 MB), and `store-clients` 2.26 times (36 MB against 16 MB). All three are above the 2x memory gate as it is written. The issue exempts only thousands of parked tasks next to a ping-pong, and `waiting 3000` has no ping-pong, so it is not exempt. Whether these shapes count as common is part of the open decision. `waiting 3000` is also much faster with `all`: 11 collections instead of 217.
- **A large live set costs time.** `live-set` keeps 200,000 entries alive while it replaces values: with `all` it copies what survives and is 30% slower, with more RSS. `list-bulk` is 21% slower (69 against 83 ms; the ranges do not overlap, though the program is short). These are the cases the tuning part has to look at.
- **Noise.** Programs under 100 ms move by several ms between runs. We also ran the older build with `off` (those runs are not in the tables). With the nursery off, the two builds should behave the same, but we did not check that. The two `off` medians differed by 10% on `ats-writers` (128 against 116 ms) and by 32% on `logger-disabled` (317 against 240 ms); we did not look into why. So read differences of that size on short programs as noise.

A second, shorter run, with the machine kept quiet for it, on four of the shapes: `off` against `all` with reuse, 3 timed runs each (fastest and slowest in brackets), RSS and collections as above. It agrees with the first:

| Program | off ms | all ms | RSS MB off / all | collections off / all | stop-the-world ms off / all |
|---|--:|--:|--:|--:|--:|
| `self-check` | 7487 (7449–7497) | 6473 (6435–6549) | 547 / 469 | 15 / 11 | 1034.1 / 372.8 |
| `maps` | 58 (54–62) | 28 (25–39) | 41 / 14 | 1 / 0 | 0.4 / 0.0 |
| `parallel-alloc` | 218 (211–223) | 171 (166–175) | 41 / 39 | 14 / 2 | 4.6 / 1.2 |
| `waiting 3000` | 2630 (2623–2822) | 1336 (1268–1342) | 41 / 164 | 217 / 13 | 234.9 / 17.3 |

What we did not measure: the `alloc` program of #2175 at 1, 4 and 8 tasks against as many processes, the HTTP server under load, instruction counts and the check-mode runs. Those are for the gates of the last part.

## Run it yourself

```sh
git clone https://github.com/agentica-lang/agentica && cd agentica
git checkout fe3840f
git submodule update --init
make AGENTICA_GC=vendored

dist/agentica compile benchmarks/programs/maps.agc -o maps.agcb
for mode in off all; do
  AGENTICA_GC_YOUNG=$mode /usr/bin/time -f "$mode: %e s, %M KB" dist/agentica run -- maps.agcb > /dev/null
  AGENTICA_GC_YOUNG=$mode AGENTICA_VM_TRACE=gc AGENTICA_VM_TRACE_FILE=gc-$mode.trace \
    dist/agentica run -- maps.agcb > /dev/null
  grep ' pauses ' gc-$mode.trace     # total_us is the stop-the-world time, count the collections
done

AGENTICA_GC_YOUNG=all /usr/bin/time -f "%e s, %M KB" dist/agentica --no-cache check compiler/front_end.agc
```

For "before reuse", build `b75c598` the same way. Run each mode several times, in turns, on a quiet machine.

## A finding upstream in libgc

Working on [#2175](https://github.com/agentica-lang/agentica/issues/2175), before the nursery, we found why tasks that allocate on several schedulers waited so long on libgc's allocation lock. libgc's `GC_pause()` is meant to spin a little between attempts to take the lock. Its loop body emits no instruction, so clang removes the loop (gcc keeps a short one), and a contended wait goes almost at once to a futex sleep and a wake-up. We reported it as [bdwgc#1021](https://github.com/bdwgc/bdwgc/issues/1021). The numbers in that issue come from a clang build of libgc on a 4-core x86-64 machine, with each thread allocating about 13.5M small objects. At 4 threads: wall time 1.78 s without a CPU spin hint and 1.20 s with one, and system time 1.09 s and 0.11 s. 4 separate processes took 0.78 s, so the hint helps but does not remove the cost of the lock.

We sent [bdwgc#1023](https://github.com/bdwgc/bdwgc/pull/1023), which adds a spin hint in `GC_pause()` (`pause` on x86, `isb` on aarch64). On 10 December 2026 libgc's maintainer replied that they would polish and commit a fix, and we are grateful for the quick answer. At the time of writing the issue and our PR are open, and the PR is there for them to use or replace. Until then, the Linux and macOS release binaries of Agentica compile libgc with the same hint in a small wrapper (since 0.42.1); a source build that links the system libgc does not have it. Both `off` and `all` in the tables above have the hint. The nursery attacks the same lock from the other side: with chunks, a task takes it once per chunk instead of once per small block.

## Links

- [agentica#2217](https://github.com/agentica-lang/agentica/issues/2217), the plan of this work and its gates
- [agentica#1695](https://github.com/agentica-lang/agentica/issues/1695), the memory model and the survival numbers
- [agentica#2175](https://github.com/agentica-lang/agentica/issues/2175), allocation across schedulers
- [bdwgc#1021](https://github.com/bdwgc/bdwgc/issues/1021) and [bdwgc#1023](https://github.com/bdwgc/bdwgc/pull/1023)
