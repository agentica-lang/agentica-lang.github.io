---
title: agentica-micro measured against the C VM
description: agentica-micro, the small Rust VM, is 6 to 13 times slower than the C VM without its JIT on four small programs, and uses 0.22 to 0.39 of its peak memory.
date: 2026-12-15T19:15:57Z
draft: false
tags: [performance, benchmark, vm, micro]
---

Agentica has two VMs that run the same bytecode. The main one is written in C. It has a tracing garbage collector and a JIT, and it is the VM of the `agentica` binary. [agentica-micro](https://github.com/agentica-lang/agentica-micro) is a second one, written in Rust, and it is experimental. It has no JIT and no tracing collector: values are reference counted, so each one is freed when its last owner lets go. Its core is `no_std`, so it can run on a board with no operating system, and the `--max-heap` flag caps the memory of a run. It also runs on Linux and on WASI.

The two VMs are built for different places: the C VM for speed, micro for small targets and a bounded heap. The question of this post is what micro's design costs and what it saves. We ran four small algorithm programs on both, with the same bytecode, and measured time and peak memory.

## Method

- **The same bytecode.** Each program was compiled once with Agentica 0.44.0-beta.1 (`agentica compile F.agc -o F.agcb`), and the same `.agcb` file ran on every VM. The compiler is the Linux x86_64 release archive, checked against its `SHA256SUMS`.
- **The C VM**, with `agentica run --jit off`. This is the fair comparison, because micro has no JIT. `--jit on` is a reference column.
- **micro**, built from source in Cargo release mode at commit `01762c1` (it reports `agentica-micro 0.1.1`), with the `overflow-checks = true` that the repo sets in its release profile. It is not the released binary: the support for 0.44.0-beta.1 bytecode was not in a release yet.
- **Timing.** `/usr/bin/time` for elapsed time and max RSS. 5 rounds; in each round, for each program, the three runs went one after the other (no JIT, JIT, micro). The tables show the median.
- **Machine.** A 4-core x86 laptop-class CPU, 12 GB RAM, Linux, shared with other jobs.
- **Output.** Both VMs, and the C VM with the JIT, printed byte-identical output for every program.

The programs are plain code with immutable lists (`set`, `push`), integer arithmetic and fixed seeds, sized by hand so the C VM runs them in 0.2 to 0.6 s without the JIT:

- **TSP**: Held-Karp for 16 cities, then nearest neighbour and 2-opt for 200 cities.
- **queens**: n-queens, n = 11 (2680 solutions).
- **sieve**: a sieve of primes up to 500000.
- **words**: sort 200000 Ints, then count them in a Map of 5000 keys.

## The numbers

Elapsed seconds and max RSS in KiB. The ratios are micro divided by the C VM without the JIT.

| Program | C VM, no JIT | C VM, JIT | micro | Time ratio | RSS ratio |
|---|---:|---:|---:|---:|---:|
| TSP | 0.57 s / 40088 | 0.28 s / 40288 | 7.34 s / 15624 | 12.9x | 0.39x |
| queens | 0.19 s / 12476 | 0.08 s / 11556 | 2.16 s / 2760 | 11.4x | 0.22x |
| sieve | 0.61 s / 64464 | 0.60 s / 58200 | 4.50 s / 15708 | 7.4x | 0.24x |
| words | 0.20 s / 39340 | 0.17 s / 47580 | 1.21 s / 14572 | 6.0x | 0.37x |

The spread of the 5 runs, in seconds: TSP 0.56 to 0.69 without the JIT, 0.27 to 0.36 with it, 7.07 to 7.46 on micro; queens 0.19 to 0.23, 0.07 to 0.08 and 2.13 to 2.18; sieve 0.60 to 0.66, 0.58 to 0.79 and 4.43 to 4.68; words 0.18 to 0.22, 0.16 to 0.21 and 1.15 to 1.35. A program that only prints hello takes 0.00 s on both, with a max RSS of 5.5 to 5.9 MB on the C VM and 2.8 MB on micro.

## What the numbers say

- **micro is 6x to 13x slower than the C VM without its JIT** on these four programs. The gap is smallest on words (6.0x) and largest on TSP (12.9x).
- **micro uses 0.22x to 0.39x of the peak RSS.** On queens that is 2760 KiB against 12476; on the other three it is about 15 MB against 39 to 64 MB.
- **The JIT doubles TSP and queens** (0.57 to 0.28 s, 0.19 to 0.08 s) **and does nothing for sieve and words**, where the time goes in builtins (`List.set`, `sort`, `Map.put`). The words times with and without the JIT are within the spread of the runs.
- Both VMs printed the same output on every program, so the bytecode meant the same on these cases.

## Limits

- **RSS is not live data.** The C VM is a tracing collector with a 32 MB initial heap, so its RSS includes heap that is reserved and not live. micro frees at once. Part of the RSS gap is this, so the ratio is not a ratio of live data in either VM.
- The timer has a resolution of 10 ms. A C VM run of 0.17 to 0.20 s carries about 5% of error from that alone.
- One machine, one session, shared with other jobs. Read the ratios as rough.
- Four small programs in one style, with immutable lists. A program that uses other builtins could differ.
- The runs are short (0.1 to 0.6 s on the C VM), so the warm-up of the JIT is a visible part of its time.
- These numbers were taken before micro accepted bytecode from Agentica 0.45. The bytecode format is the same.

## One of the programs

This is the whole of queens. The same file, compiled once, ran on both VMs:

```agentica
def solve(n: Int, row: Int, cols: List[Bool], d1: List[Bool], d2: List[Bool]) -> Int
  if row == n
    return 1
  end
  count = 0
  for c in 0...n
    a = row + c
    b = row - c + n - 1
    if !cols[c] && !d1[a] && !d2[b]
      count += solve(n, row + 1, cols.set(c, true), d1.set(a, true), d2.set(b, true))
    end
  end
  count
end

def main() -> Void
  n = 11
  puts("queens #{n}: #{solve(n, 0, List.repeat(false, n), List.repeat(false, 2 * n), List.repeat(false, 2 * n))}")
end
```

Run it on the C VM with `agentica run --jit off -- queens.agcb`, and on micro with `agentica-micro run -- queens.agcb`. Both print `queens 11: 2680`.

## Where micro is going

The roadmap names the first board target and O(1) string operations, and the project measures binary size and the time to start and run a small program ([roadmap](https://www.agentica-lang.com/agentica-micro/roadmap/)). It is experimental.

## Links

- [agentica-micro](https://github.com/agentica-lang/agentica-micro), the Rust VM, and its [documentation](https://www.agentica-lang.com/agentica-micro/)
- [agentica](https://github.com/agentica-lang/agentica), the language and the C VM
