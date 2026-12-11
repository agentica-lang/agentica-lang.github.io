---
title: Agentica 0.43.0
description: Agentica 0.43.0 reports an out-of-memory stop once across schedulers, and a cancelled File.read_line or File.read_bytes gives its data back to the handle.
date: 2026-12-11T02:04:35Z
draft: false
tags: [release]
---

Agentica 0.43.0 is out. It gathers its [beta](https://github.com/agentica-lang/agentica/releases/tag/0.43.0-beta.1) and has no breaking changes. It is a bug fix release; the full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.43.0/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.43.0).

## What is new

### Out of memory is reported once

A program that runs out of memory or reaches `--max-heap` on several schedulers at once now reports it once, not once per scheduler.

### A cancelled file read keeps its data

A `File.read_line` or `File.read_bytes` whose task is cancelled while the read runs gives the line or bytes back to the handle, so the next reader of a handle that tasks share gets them. In a cancelled task, both calls give `error("task: cancelled")` and leave the line or bytes for that next reader.

## Try it

Download the archive of your system from the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.43.0), check it against `SHA256SUMS`, unpack it and put the `bin` folder of the unpacked `agentica-0.43.0-<platform>` folder on your `PATH`. On Linux x86-64:

```sh
sha256sum -c --ignore-missing SHA256SUMS
tar -xzf agentica-0.43.0-linux-x86_64.tar.gz
agentica-0.43.0-linux-x86_64/bin/agentica --version
```

If something breaks, [open an issue](https://github.com/agentica-lang/agentica/issues).
