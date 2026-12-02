---
title: agc-redis-s, a Redis-compatible server in Agentica, measured against Redis
description: agc-redis-s answers about 60% of the requests of Redis without a pipeline and 18 to 36% with one. What profiling it found, and the two changes to the Agentica VM it led to.
date: 2026-12-02T07:30:00Z
draft: false
tags: [performance, benchmark]
---

[agc-redis-s](https://github.com/agentica-lang/agc-redis-s) is an in-memory server that speaks the Redis protocol (RESP2), written in Agentica. We ran `redis-benchmark` against it and against the official Redis on the same machine. This post shows the numbers, what a profile of the server showed, what we changed in the Agentica VM because of it, and one thing we measured and left alone.

## What agc-redis-s is

- A subset of Redis. `redis-cli` and client libraries work with it, and its error texts are those of Redis.
- Memory only: no persistence, no Lua, no cluster, no replication.
- One actor owns the data, as the single thread of Redis does. `--shards N` splits the keys across N actors by hash slot.
- Strings, keys and expiry, hashes, lists, sets and sorted sets, and transactions (`MULTI`, `EXEC`, `WATCH`) are in. Pub/sub ([#11](https://github.com/agentica-lang/agc-redis-s/issues/11)) and the blocking list commands ([#12](https://github.com/agentica-lang/agc-redis-s/issues/12)) are not yet.

The sorted set and transaction pull requests ([#73](https://github.com/agentica-lang/agc-redis-s/pull/73), [#78](https://github.com/agentica-lang/agc-redis-s/pull/78), [#79](https://github.com/agentica-lang/agc-redis-s/pull/79), [#81](https://github.com/agentica-lang/agc-redis-s/pull/81)) were each checked against Redis 8.4.0 with the same requests: no differences, apart from the few the pull requests name.

## How we measured

`make bench REDIS_PORT=N` runs [`tools/bench.py`](https://github.com/agentica-lang/agc-redis-s/blob/main/tools/bench.py) ([#72](https://github.com/agentica-lang/agc-redis-s/pull/72)). It starts agc-redis-s on a free port and uses an empty Redis that is already running. Both get the same `redis-benchmark` flags.

- Machine: AMD Ryzen 5 3550H (4 cores, 8 threads), 13 GiB RAM, Linux.
- agc-redis-s on Agentica 0.40.0, `--shards 1`, one scheduler per thread (the default). Redis 8.4.0 with no persistence (`save ''`, `appendonly no`) and one I/O thread. redis-benchmark 8.0.2.
- 50 clients. Without a pipeline, 20,000 requests per test; with `-P 16`, 100,000. One key per test.
- Each case ran 3 times, the two servers in turn (agc-redis-s first), each after a `FLUSHALL`. The table shows the median.

The setups are not the same: agc-redis-s may use all 8 threads, and Redis answers on one. The machine also runs 2 CI runners and other work. That work was paused for the run (load 0.7 before, 1.7 after), but take the numbers as a guide, not as exact.

## Where it stands

The ratio is agc-redis-s divided by Redis: 0.60 means 60% of the requests per second of Redis.

| Command | Flags | agc-redis-s req/s | Redis req/s | Ratio | agc-redis-s p50 ms | Redis p50 ms |
|---|---|--:|--:|--:|--:|--:|
| PING_INLINE | -c 50 | 55402 | 80321 | 0.69 | 0.455 | 0.327 |
| PING_MBULK | -c 50 | 56818 | 75472 | 0.75 | 0.455 | 0.311 |
| SET | -c 50 | 50761 | 84034 | 0.60 | 0.519 | 0.303 |
| GET | -c 50 | 54645 | 85106 | 0.64 | 0.487 | 0.303 |
| INCR | -c 50 | 54496 | 82988 | 0.66 | 0.495 | 0.303 |
| LPUSH | -c 50 | 50761 | 84034 | 0.60 | 0.535 | 0.303 |
| LPOP | -c 50 | 51680 | 83682 | 0.62 | 0.511 | 0.295 |
| SADD | -c 50 | 53619 | 84746 | 0.63 | 0.511 | 0.303 |
| HSET | -c 50 | 50891 | 84034 | 0.61 | 0.519 | 0.311 |
| MSET (10 keys) | -c 50 | 33613 | 84034 | 0.40 | 1.263 | 0.319 |
| PING_INLINE | -c 50 -P 16 | 373134 | 1030928 | 0.36 | 1.967 | 0.639 |
| PING_MBULK | -c 50 -P 16 | 326797 | 1176471 | 0.28 | 2.199 | 0.407 |
| SET | -c 50 -P 16 | 180832 | 694444 | 0.26 | 4.087 | 0.983 |
| GET | -c 50 -P 16 | 205339 | 900901 | 0.23 | 3.687 | 0.727 |
| INCR | -c 50 -P 16 | 184843 | 847458 | 0.22 | 4.103 | 0.807 |
| LPUSH | -c 50 -P 16 | 129199 | 719424 | 0.18 | 5.311 | 0.991 |
| LPOP | -c 50 -P 16 | 124688 | 666667 | 0.19 | 5.143 | 1.063 |
| SADD | -c 50 -P 16 | 162602 | 847458 | 0.19 | 4.487 | 0.807 |
| HSET | -c 50 -P 16 | 168634 | 704225 | 0.24 | 4.215 | 0.991 |
| MSET (10 keys) | -c 50 -P 16 | 63694 | 281690 | 0.23 | 11.519 | 2.567 |

Without a pipeline, agc-redis-s answers about 60% of the requests of Redis (40% for MSET), with a p50 of about 0.5 ms against 0.3 ms. With `-P 16` it answers 18 to 36%.

## Where the time went

We profiled the server under `redis-benchmark -c 50 -P 16` on Agentica 0.40.0, with Agentica's own profiler and the collector's statistics. Four things stood out.

**One store actor does all the key work.** Under `-P 16`, the store task was busy 95 to 97% of the time, at about 409 VM steps per SET, a ceiling of about 200k SET/s. Much of its work was not key work: building the call (17% of its steps), dispatch, which lowercases the command name a second time (8.5%), parsing SET options (4.6%) ([agc-redis-s #75](https://github.com/agentica-lang/agc-redis-s/issues/75)). Reading the RESP request and parsing its integers were 62% of the steps of a SET and 53% of a PING ([#77](https://github.com/agentica-lang/agc-redis-s/issues/77)).

**Collections cost more as the live data grows.** With a 200,000-element list in the store, a SET run spent 654 ms of 1,678 ms (39%) in stop-the-world collections, 29 of them. LPUSH spent 26%, LPOP 23%. With a small store, collections were about 1.5%, so this only shows with real data. Setting `AGENTICA_GC_HEAP=256M` gave 4 collections, and SET went from 121k to 171k req/s (+42%), LPUSH from 105k to 136k (+29%) ([agentica #2077](https://github.com/agentica-lang/agentica/issues/2077)).

**Each byte read was a call.** `Bytes.at` and `Bytes.length` were calls into the VM, not inlined by the JIT as the `List` ones are. A scan loop cost 28 ns per byte on `Bytes` against 16 ns per item on a `List[Int]`, and a RESP SET made about 40 such calls. There was no way to find a byte or parse an integer in place, so a parser cut a slice and turned it into a `String` first ([agentica #2076](https://github.com/agentica-lang/agentica/issues/2076)).

**More schedulers, more CPU per request.** At 8 schedulers, a SET took 18.8 µs of CPU against 9.8 µs at 1. Our first guess was idle schedulers spinning ([agentica #2078](https://github.com/agentica-lang/agentica/issues/2078)). That guess was wrong; more below.

## What changed in the core

Both changes are on master and ship in the next release (0.41.0).

### The heap grows with the live data

[PR #2079](https://github.com/agentica-lang/agentica/pull/2079): after each collection, the VM lets about twice the live data be allocated before the next one, at most 256 MiB. A program with a large live set collects about half as often. Small programs and the 32 MB floor do not change. `--max-heap` still bounds the heap, and `AGENTICA_GC_HEAP=0` turns the growth off.

The PR measured it with a new benchmark, `live-set`: the store of agc-redis-s in one task, without the network. 200,000 entries stay live while 400,000 requests replace and read values. Master against the first head of the PR (Linux x86-64, system libgc 8.2.8, `benchmarks/run.py --runs 2`), median of 3 alternating rounds:

| | before | after |
|---|---:|---:|
| live-set time (33 MB live) | 1.126 s | 1.056 s (-6%) |
| live-set collections | 33 | 17 |
| live-set heap after the last collection | 64 MB | 112 MB |
| live-set max RSS | 76 MB | 128 MB |
| self-compile of the front end (~300 MB live) | 13.83 s, 705 MB RSS | 12.50 s (-10%), 729 MB RSS |

The cost is memory: the heap is about three times the live data up to 128 MiB live, where it was about two times. A bigger heap does not always buy more: in a dev run on an earlier version of `live-set`, a 256 MB floor was slower than 128 MB, from page faults on the fresh heap.

### Bytes reads in the JIT, `Bytes.index` and `Bytes.to_i`

[PR #2081](https://github.com/agentica-lang/agentica/pull/2081): compiled code now reads `Bytes.length`, `b.size` and `b[i]` itself, with no call. Two builtins are new: `Bytes.index(byte, from)` finds a byte with `memchr`, and `Bytes.to_i(start, length)` parses the decimal Int in a byte range with no copy. Reading a RESP header with them looks like this (from the `resp-scan` benchmark of the PR):

```agentica
lf = buf.index(LF, at).unwrap!
size = buf.to_i(at + 1, lf - at - 2).unwrap!
at = lf + 1
```

| program | before | after |
|---|---:|---:|
| loop of `buf[i]` over 640 KB, 20 times | 0.378 s | 0.178 s |
| `resp-scan`, the old way (byte loop, slice, `String`, `to_i`) | 0.70 s | 0.54 s |
| `resp-scan` with `index` and `to_i` | n/a | 0.38 s |

The `b[i]` loop is the median of 5 runs; the `resp-scan` rows are single dev runs. On agc-redis-s itself the change moved between -2.6% and +5.7%, within the noise ([the A/B](https://github.com/agentica-lang/agentica/pull/2081#issuecomment-7325111438), `-P 16`, medians of 3 rounds). With 3-byte values, SET went from 166.7k to 172.7k req/s (+3.6%) and GET from 197.6k to 198.8k (+0.6%). agc-redis-s does not use `index` and `to_i` yet, and its reader scans only short header lines byte by byte. A prototype in agc-redis-s that parses the digits in place, written before the new builtins, cut the parse time of a SET from 2.9 to 1.73 µs and of a PING from 1.45 to 0.93 µs ([#77](https://github.com/agentica-lang/agc-redis-s/issues/77)).

The README table above is still on 0.40.0. We will run `make bench` again on 0.41.0.

## What we measured and left alone

The issue said idle schedulers spin and burn CPU. We counted every pause of the spin with a temporary counter and ran `redis-benchmark` SET at 1 to 8 schedulers ([the measurement](https://github.com/agentica-lang/agentica/issues/2078#issuecomment-7327867695)):

| load | schedulers | req/s | CPU µs/req | spin time / all CPU |
|---|---:|---:|---:|---:|
| `-c 50 -P 16` | 1 | 100k | 10.0 | — |
| `-c 50 -P 16` | 2 | 175k | 13.3 | 0.03 s / 4.0 s |
| `-c 50 -P 16` | 4 | 177k | 18.3 | 0.58 s / 5.5 s |
| `-c 50 -P 16` | 8 | 178k | 18.5 | 0.50 s / 5.6 s |
| `-c 50 -P 1` | 8 | 51k | 92.7 | 0.14 s / 4.6 s |
| `-c 1 -P 1` | 8 | 12k | 110 | 0.61 s / 2.2 s |

Throughput stops at about 175k req/s from 2 schedulers on, so the extra schedulers have little to do. Their CPU goes mostly to spreading the work: wakes through futex, cache traffic, and two threads on one core. The spin is about 10% of it. With no load, 8 schedulers used 2 ticks in 3 s.

Every spin variant we tried at 8 schedulers was equal or worse:

| variant | `-c 1` req/s, µs/req | `-c 50 -P 1` | `-c 50 -P 16` |
|---|---|---|---|
| current | 12.4k, 110 | 53.4k, 91.4 | 173k, 18.9 |
| no spin | 8.3k, 132 | 51k, 91.4 | 168k, 16.8 |
| 2 µs budget | 7.0k, 157 | 53.5k, 91.2 | 164k, 17.9 |
| no level growth | 7.9k, 150 | 52.5k, 91.8 | 165k, 18.7 |
| sync lock spin off | — | 49.6k, 97.0 | — |

Turning the spin down saves at most about 2 µs per request at saturation (18.9 to 16.8 µs with no spin), and costs 33 to 44% of the throughput of a single client, which waits for every reply. A lower default scheduler count would help only programs like this one, which stop scaling at about 2 schedulers, and would take parallelism from CPU-bound programs. So we changed nothing and closed the issue.

## What is next

In agc-redis-s, the profile left three issues:

- [#75](https://github.com/agentica-lang/agc-redis-s/issues/75): the connection resolves the command, checks it and parses its options, so the store actor only reads and changes keys. The estimate is about 150 to 200 steps per SET instead of 409.
- [#77](https://github.com/agentica-lang/agc-redis-s/issues/77): the RESP reader parses lengths in place. The prototype above cut CPU per request by 12% at 8 schedulers. On 0.41.0 it can use `Bytes.index` and `Bytes.to_i`.
- [#76](https://github.com/agentica-lang/agc-redis-s/issues/76): lists as a deque instead of a `Map[Int, Bytes]`. On a 100k-element list a `Map.put` costs about 1.65 µs against 0.25 µs on a small map, and an LPUSH costs about 150 µs per shard message against 77 to 88 µs for a SET.

Then pub/sub, the blocking list commands, and the Redis test suite run against the server ([#13](https://github.com/agentica-lang/agc-redis-s/issues/13)).

In the VM, one question has no issue of its own yet: without a pipeline, a raw VM TCP echo with no app logic reaches only 61 to 67k req/s at any scheduler count, against 80 to 85k for Redis. That points at the park and wake path through the I/O thread (noted in [#2078](https://github.com/agentica-lang/agentica/issues/2078)). It needs its own investigation.

## Links

- [agc-redis-s](https://github.com/agentica-lang/agc-redis-s) and its [Speed section](https://github.com/agentica-lang/agc-redis-s#speed)
- [agentica #2077](https://github.com/agentica-lang/agentica/issues/2077) and [PR #2079](https://github.com/agentica-lang/agentica/pull/2079): the heap
- [agentica #2076](https://github.com/agentica-lang/agentica/issues/2076) and [PR #2081](https://github.com/agentica-lang/agentica/pull/2081): `Bytes`
- [agentica #2078](https://github.com/agentica-lang/agentica/issues/2078): the scheduler spin
- [Agentica](https://www.agentica-lang.com/agentica/)
