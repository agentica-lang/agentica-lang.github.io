---
title: Agentica 0.45.2
description: Agentica 0.45.2 brings back the speed of 0.44.0 for programs where several tasks allocate at once, by going back to the release line of the garbage collector.
date: 2026-12-15T19:28:51Z
draft: false
tags: [release]
---

Agentica 0.45.2 is out. It fixes one slowdown and has no breaking changes. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.45.2/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.45.2).

## What is fixed

### Tasks that allocate at once

With 4 to 8 tasks allocating at the same time, programs are as fast as on 0.44.0 again. 0.45.0 had moved the Linux and macOS builds to the development line of libgc, the garbage collector the VM uses. That line collects after each growth of the heap, so a program whose heap is growing, as the records of these tasks fill it, collected many more times than before. libgc is back to its `release-8_2` line, with the lock spin hint on every platform, as in 0.44.0.

We measured it on a program where the tasks parse 600,000 lines into records and send them to the main task, on a 4-core x86 laptop-class CPU with a busy system, so read the rates as rough. Each row is the median of 7 runs; "bad" is the build that collects after each growth of the heap, "fixed" is the one of 0.45.2:

| tasks | collections, bad / fixed | records per second, bad / fixed | bad over fixed |
|---|---|---|---|
| 4 | 37 / 11 | 460,475 / 649,350 | 0.71 |
| 8 | 42 / 12 | 459,418 / 768,245 | 0.60 |

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.45.2), check it against `SHA256SUMS`, unpack it and put the `bin` folder of the unpacked `agentica-0.45.2-<platform>` folder on your `PATH`. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.45.2-linux-x86_64.tar.gz
agentica-0.45.2-linux-x86_64/bin/agentica --version
```

The macOS arm64 archive comes later.

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
