---
title: Agentica 0.47.1
description: Agentica 0.47.1 compiles the test files of a folder together, so the first run of a project with many tests is much faster.
date: 2026-12-22T07:07:36Z
draft: false
tags: [release]
---

Agentica 0.47.1 is out. It makes one change, to the speed of `agentica test`, and has no breaking changes. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.47.1/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.47.1).

## What is new

### Test files are compiled together

Each test file is a program of its own. Until now, a module that 30 test files import was compiled 30 times. Now `agentica test` compiles the test files of a folder together, and a module that they share is compiled once:

```sh
agentica test test
```

This is the CPU time of a run with an empty cache and `--jobs 1`, the median of 3 runs, measured while the change was developed:

| Project | Before | After |
|---|---|---|
| 30 test files over 80 modules | 165.9 s | 13.8 s |
| 8 test files over one module of 28,000 lines | 21.0 s | 3.6 s |
| 30 test files that share nothing | 5.2 s | 7.8 s |

The last row is the cost: test files that share nothing are read once to find that out, and the run uses more memory (341 MB, against 109 MB).

Nothing else changes. Each file still has its own entry in the cache, so a second run with no edits compiles nothing, and an edit of one test compiles that file alone. The results of the tests and their order are the same as before, also with `--jobs`, `--isolate` and `--coverage`.
