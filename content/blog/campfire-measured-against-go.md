---
title: A Campfire port in Agentica, measured against Go
description: An Agentica port of Campfire is on par with Go on the chat pages of the Campfire benchmark (89 to 105% of Go) and behind it on files. Numbers and limits.
date: 2026-11-17T14:12:22Z
lastmod: 2026-12-02T12:00:00Z
draft: false
aliases: [/blog/campfire-faster-than-go/]
tags: [performance, benchmark, bond, agentica-db, web]
---

*Updated on 2026-12-02 with a new run. The Go image had to be rebuilt for it, and the rebuilt Go port is much faster than in the first run, so the result changed: the two ports are now on par on the chat pages, and Go is ahead on search and on files. The run of 2026-11-17 is [kept below](#the-run-of-2026-11-17).*

[agentica-campfire](https://github.com/agentica-lang/agentica-campfire) is a port of 37signals' [ONCE Campfire](https://github.com/basecamp/once-campfire), the group chat, to Agentica. It is built on [Bond](https://www.agentica-lang.com/bond/), EAG templates and [agentica-db](https://www.agentica-lang.com/agentica-db/) on SQLite. It uses the database schema of Rails Campfire, so a database that Rails made opens as it is.

The project is independent. It is not affiliated with or endorsed by 37signals. Campfire is MIT licensed (copyright 37signals, LLC), and so is the port.

Campfire has a shared benchmark, [once-campfire-verification](https://github.com/basecamp/once-campfire-verification), with ports in Go, Rust, Elixir and other languages. We ran it on the Agentica port and on the [Go port](https://github.com/basecamp/once-campfire-go). On the four chat pages it measures, the Agentica port served 89 to 105% of Go's requests per second, with a lower 99th percentile latency. Go serves files much faster. This post shows the numbers, how we got them, why the port's pages are fast, and where the comparison has limits.

## The benchmark

`bin/benchmark` starts each app in Docker on a copy of the same seeded database. It signs in as one person and asks for each route with 16 clients for 8 seconds, after a warm-up. The client asks for gzip. Every response is checked against the contract of its route: the status, the content type, and the messages the page must show, in order, with their text. One bad response fails the run. There are 3 rounds, and the order of the apps alternates. The tables show the median of the rounds.

The run in this post:

- Run `20261202-080950-7`, on 2026-12-02, harness revision `ec02deb`.
- One mini PC: an AMD Ryzen 5 3550H (4 cores, 8 threads). The server ran on CPUs 4-7 and the client on CPUs 0-3, so each had 2 cores (4 threads).
- Agentica port at `271d913`: Agentica 0.40.0, Bond 0.16.0, agentica-db 0.13.0.
- Go port at `c4ab53d`, the same revision as in the first run, in an image built again for this run (below).

The harness has no Agentica entry upstream. A small local patch adds one (the image name and the app's checkout); it does not change the load or the checks.

## The numbers

Requests per second, higher is better. The p99 is the range of the 99th percentile latency over the 3 rounds.

| Route | Go | Agentica | Agentica / Go | p99 Go | p99 Agentica |
|---|---:|---:|---:|---:|---:|
| room_show | 10034.2 | 10540.9 | 105% | 5.8–5.9 ms | 2.9–3.0 ms |
| messages_page | 10344.6 | 10622.2 | 103% | 5.7 ms | 3.0–3.4 ms |
| sidebar | 11261.5 | 11068.7 | 98% | 5.3–5.4 ms | 3.3 ms |
| search | 11242.8 | 9996.7 | 89% | 5.2–5.6 ms | 3.4 ms |

Across the 3 rounds, Go's requests per second on these pages moved by up to 3% (search: 11033 to 11373), and the port's by up to 5% (messages_page: 10124 to 10634). So room_show is a small lead for the port, messages_page and sidebar are within the spread of the rounds, and Go is ahead on search.

`room_show` is the page of a room with its last messages, `messages_page` the older messages, `sidebar` the list of rooms, and `search` a search for one word. No response of any route failed its check, and no request failed.

For scale: Rails Campfire, run by the same harness on the same machine on 2026-11-05, served these pages at 834 to 990 requests per second.

## The Go image was built again

The Go image of the first run was no longer on the machine, so we built `once-campfire-go:app` again from the same revision, `c4ab53d`. Its Dockerfile pins the Debian source package of libvips at `8.16.1-1+deb13u1`, which Debian has replaced with the security update `8.16.1-1+deb13u2`. We built it with `--build-arg LIBVIPS_VERSION=8.16.1-1+deb13u2` and the checksum of that package. No source of the Go port changed.

The rebuilt Go port is much faster than in the run of 2026-11-17: 37 to 44% more on the four pages (room_show: 6978.9 then, 10034.2 now), 58% on `up`, 70% on `avatar` and 80% on `static_css`. The run of 2026-11-17 measured Go's pages at the level of earlier runs, so we believe both numbers. We do not know why the new image is faster: the build fetched newer packages, libvips among them, but we did not profile the Go port. So the Go numbers of the first run cannot be compared with this run, and the "17 to 44% faster than Go" of the first version of this post does not hold against this Go image.

## What changed in the Agentica port

The Agentica numbers can be compared with the first run, with care: the app, Agentica, Bond and agentica-db changed, and the image was built again on newer Debian packages, as Go's was. The pages and the stylesheet are also a little larger than in the first run (room page: 25.9 KB then, 27.3 KB now). From Agentica 0.34.0 and the app at `bc8f983` to Agentica 0.40.0 and the app at `271d913`:

| Route | 2026-11-17 | 2026-12-02 | Change |
|---|---:|---:|---:|
| room_show | 10064.5 | 10540.9 | +5% |
| messages_page | 10185.2 | 10622.2 | +4% |
| sidebar | 10426.4 | 11068.7 | +6% |
| search | 9552.0 | 9996.7 | +5% |
| avatar | 7963.5 | 8791.1 | +10% |
| static_css | 18948.8 | 28285.4 | +49% |
| up | 22411.4 | 23665.7 | +6% |

The two file routes changed most, from one pull request made after a profile of them, [agentica-campfire#186](https://github.com/agentica-lang/agentica-campfire/pull/186), on [Bond 0.15.0](https://github.com/agentica-lang/bond/blob/main/CHANGELOG.md):

- **Files under `/assets` are sent before the filters.** `Bond.static(..., early: true)` answers a request for a file of the folder before the filters and the router run: no session, no sign-in check, no CSRF filter for a stylesheet. A missing file still goes through them. [agentica-campfire#188](https://github.com/agentica-lang/agentica-campfire/pull/188) has the spec that pins it. Bond 0.15.0 also keeps the headers of a file that has not changed, so a repeat request does not build them again. We think this is the main cause of the +49% of `static_css`, but the benchmark did not run between this change and this run.
- **A memo of verified avatar links.** An avatar link carries a Rails `signed_id` token, which the port checked with an HMAC on every request. It now keeps the tokens that verified, up to 4096, and only those without an expiry, so a repeat skips the HMAC, the base64 and the JSON. The sign-in filter and the read of the file still run on each request, which would explain why `avatar` gained less: +10%, again with no run in between to isolate it.

The pages rose by 4 to 6%. The app and Agentica both changed in that time (Agentica 0.34.1 to 0.40.0 came out between the runs), and we did not measure each change, so we cannot say how much of that is Agentica. Since [agentica-campfire#201](https://github.com/agentica-lang/agentica-campfire/pull/201), the image builds the stylesheet and the script itself instead of taking committed files. [agentica-campfire#206](https://github.com/agentica-lang/agentica-campfire/pull/206) moved the port to Agentica 0.40.0 for this run.

## Where Go is ahead

Go serves files much faster, and it is ahead on search:

- `avatar`, a person's picture: Go 36368.3, Agentica 8791.1 (24% of Go). The p99 is 1.8–1.9 ms for Go and 3.9 ms for the port. For each picture the port still runs the sign-in filter, with its read of the database version, and reads the file from disk. We did not profile Go's side.
- `static_css`, a stylesheet: Go 46072.6, Agentica 28285.4 (61% of Go). The two apps send different files: on the wire the port's stylesheet is 4.1 KB, gzipped, and Go's is 0.7 KB.
- `search`: Go 11242.8, Agentica 9996.7 (89% of Go), with both apps steady across the rounds.

The port is ahead on the two other routes of the run:

- `up`, the health check: Go 22345.9, Agentica 23665.7 (106% of Go).
- `post_message`, posting a message: Go 332.7, Agentica 475.3 (143% of Go). Do not read much into this one. The rounds spread very wide: Go posted 182.9 to 371.1 messages per second and the port 412.5 to 738.1. The p99 was 163–823 ms for Go and 549–2183 ms for the port, so the port's slowest posts waited longer. Every post was checked in the database afterwards. Both apps posted about a third of what they posted on 2026-11-17 (Go 1024.0, the port 1255.4). Writes on this mini PC depend on its one disk; we think the disk was slower on this day, but we did not measure it.

## Why the pages are fast

Rails Campfire keeps whole pages in a cache, for the person and the request, and drops them when `PRAGMA data_version` changes. That is a counter of SQLite that moves when any connection commits. The Go port does the same, and so does the Agentica port. The routes above write nothing, so when nothing was written, a request for one of these pages is a hit, and the benchmark mostly measures the path of a hit. On that path, the two ports do different amounts of work.

**One read of the version, with no hand-off.** The port reads `data_version` on one read-only SQLite connection, opened once, with the statement prepared once. A read is three plain calls into SQLite: step, read the column, reset. There is no task switch and no thread hop. Readers on different schedulers take turns with a token in a channel of one place, so a reader that waits is a parked task, not a parked thread. Before this change, the read went through a pool of one connection, and the whole app topped out near 3,500 cached pages per second.

**No query for the session on a hit.** The person of a session is kept in memory for one version of the database. A sign-out, a ban or a rename is a commit, so it gives a new version and the next request looks the session up again. The signed cookie is still checked on every request. So a hit reads the version once and runs no SQL query. In the Go code, a request for a cached page checks the session with two SQL queries and reads the version twice. We read that code; we did not profile the Go port, so we do not know how much this costs it.

**The page is kept as bytes.** The cached page is sent as `Bytes`, with no step through text. Before, it was cut out of a string, which walked every character of a page that has a non-ASCII character: about 140 µs per request.

**The VM does the HTTP work in C.** Each connection is one task. The VM runs one scheduler thread per CPU it may use, and since Agentica 0.33.0 a connection's reads and writes run on the scheduler of its task. It parses the request head in C (picohttpparser behind a strict adapter), and it checks and writes the response head in C. The page cache is a shared table of the VM, which tasks on every scheduler read.

**A larger first heap.** The image starts the garbage collector with a 32 MB heap. With the default heap it collected every few requests.

**A smaller page.** The port has its own markup. Go's room page is 374 KB before gzip, close to the 415 KB of Rails. On a hit Go sends gzip bytes from its cache, so it does not compress again, but it is not the same page. The port does not gzip its pages, so on the wire they are about the same size (in this run, room page: 27 KB against Go's 21 KB; older messages: 20 KB against 13 KB).

EAG templates and the native SQLite driver of agentica-db work on a miss. An EAG template is checked and compiled to bytecode with the file that holds it, so a page is built by the VM with no template engine at run time. The native driver is a C module with a cache of prepared statements; a one-row query costs about a tenth of the older FFI driver's. On a hit neither runs, so they are not the main reason for the numbers above.

## How it got here

On 2026-11-06 the same four pages were at 44 to 50% of Go. By 2026-11-08 (Agentica 0.27.0, app at `8a7616e`) they were at 107 to 134%. In between came the version read above, the native SQLite driver, the page body as bytes with the larger heap, and Agentica 0.27.0, among other changes to the app. From there to the run of 2026-11-17 (Agentica 0.34.0, app at `bc8f983`), the port's pages rose by 6 to 11% while Go's moved by 2% or less. To this run they rose by 4 to 6% more, and the rebuilt Go image rose by 37 to 44%. The percentages against Go of the earlier runs were against the older Go image. Some of the pull requests measured their change with a local load test, but the benchmark ran only every few changes, so we cannot give each change its share. The steps are in the [pull requests](https://github.com/agentica-lang/agentica-campfire/pulls?q=is%3Apr+is%3Amerged) and the history of the README.

## The run of 2026-11-17

The first version of this post. Run `20261117-180015-7`, then run `20261117-180912-7` right after it, which measured `avatar`, `static_css` and `post_message` again. Agentica port at `bc8f983` (Agentica 0.34.0, Bond 0.13.0, agentica-db 0.11.0), Go port at `c4ab53d` in the older image, same machine and settings.

| Route | Go | Agentica | Agentica / Go | p99 Go | p99 Agentica |
|---|---:|---:|---:|---:|---:|
| room_show | 6978.9 | 10064.5 | 144% | 6.8–8.0 ms | 3.0–3.2 ms |
| messages_page | 7398.3 | 10185.2 | 138% | 6.6–7.3 ms | 3.1–3.4 ms |
| sidebar | 8068.0 | 10426.4 | 129% | 6.5–7.1 ms | 3.5–3.7 ms |
| search | 8187.4 | 9552.0 | 117% | 6.6–6.8 ms | 3.4–3.8 ms |

Across those rounds, Go's requests per second moved by up to 8% (room_show: 6584 to 7134), and the port's by up to 3%. On the other routes: `avatar` Go 21404.6, Agentica 7963.5 (37%); `static_css` Go 25526.0, Agentica 18948.8 (74%); `post_message` Go 1024.0, Agentica 1255.4 (123%), from the second run; `up` Go 14130.5, Agentica 22411.4 (159%), from the first. In the first run of that day Go's file numbers were low and spread wide (avatar: 18212 to 21248), and Go posted only 634.4. Go was ahead on writes in the run of 2026-11-07, on Agentica 0.26.1: 1135.3 posts per second against the port's 906.6.

## Limits

- One machine, a mini PC, with 2 cores for the server. More cores could change the order.
- SQLite only, one person, one room, one search word, 16 clients.
- The Go image was built again for this run, with a newer libvips package, and it is much faster than the older image. We did not find out why.
- Writes are one route, on the one disk of a mini PC. The rounds of this run spread by up to 2x, and both apps posted about a third of what they posted on 2026-11-17.
- The pages are not byte for byte the same. The harness checks the messages in each page, not the markup.
- On a hit, the port does not refresh the time of the session's last activity; it does so only when it looks the session up. Go checks it on every request.
- The port is not at parity with Campfire yet. The missing parts are in [docs/plan.md](https://github.com/agentica-lang/agentica-campfire/blob/main/docs/plan.md).
- We compared with Go only. The harness has other ports that we did not run.

## Run it yourself

You need Docker and a machine with nothing else running. In a checkout of agentica-campfire:

```sh
bench/run.sh --setup
cd ~/apps/bench/once-campfire-agentica
git fetch origin && git checkout --detach 271d913
docker build --build-arg CAMPFIRE_REVISION="$(git rev-parse HEAD)" -t once-campfire-agentica:app .
cd -
bench/run.sh --apps go,agentica
```

`bench/run.sh` clones the harness at `ec02deb` into `~/apps/bench`, clones the port next to it, applies the local patch, builds the load generator and seeds the database. Then it runs `bin/benchmark` with the server on CPUs 4-7 and the client on CPUs 0-3. The image carries the revision it was built from, and `bench/run.sh` refuses to run an image whose revision is not the one of the clone that the harness records. The Go port needs its own image (`once-campfire-go:app`, built from a checkout of it at `c4ab53d` next to the harness; on Debian 13 today, with `LIBVIPS_VERSION=8.16.1-1+deb13u2` and the checksum of that package's `.dsc` as `LIBVIPS_DSC_SHA256`). The method is in [docs/benchmarks.md](https://github.com/agentica-lang/agentica-campfire/blob/main/docs/benchmarks.md) and the steps in [bench/README.md](https://github.com/agentica-lang/agentica-campfire/blob/main/bench/README.md).

## Links

- [agentica-campfire](https://github.com/agentica-lang/agentica-campfire), the port
- [once-campfire-verification](https://github.com/basecamp/once-campfire-verification), the benchmark
- [once-campfire-go](https://github.com/basecamp/once-campfire-go), the Go port
- [once-campfire](https://github.com/basecamp/once-campfire), Campfire
- [Bond](https://www.agentica-lang.com/bond/) and [agentica-db](https://www.agentica-lang.com/agentica-db/)
- [Agentica](https://www.agentica-lang.com/agentica/)
