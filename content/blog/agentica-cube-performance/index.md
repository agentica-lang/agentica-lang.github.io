---
title: agentica-cube, a ClassiCube server in Agentica, measured
description: "agentica-cube, a ClassiCube server in Agentica: its design, its benchmark numbers, and a side-by-side comparison with a C and a C# server."
date: 2026-12-16T12:00:00Z
draft: false
tags: [performance, benchmark, networking, agentica-db]
---

[agentica-cube](https://github.com/agentica-lang/agentica-cube) is a [ClassiCube](https://www.classicube.net/) server written in Agentica. You join with the ClassiCube client (version 0.30 of the classic protocol, protocol 7), build with your friends and chat. It was written to show what Agentica can do for networking: many connections, each with its own tasks, around one shared world.

The project is independent. It is not affiliated with or endorsed by ClassiCube.

This post says how the server is built, what its benchmark measures, the numbers, a comparison with two other ClassiCube servers, and what they do and do not tell. The numbers come from [docs/benchmarks.md](https://github.com/agentica-lang/agentica-cube/blob/main/docs/benchmarks.md) of the repository. The first tables are on Agentica [0.45.2](https://github.com/agentica-lang/agentica/releases/tag/0.45.2); the comparison ran on Agentica 0.46.0.

## What it is

- Up to 127 players in one world, who see each other move, build and chat.
- Flat worlds, or hills, caves, lakes and trees from a seed (the terrain generator is ClassiCube's own, in C, called through an `extern module`).
- The world is saved as you build, into SQLite through [agentica-db](https://github.com/agentica-lang/agentica-db), and is there after a restart.
- TCP comes from [dock](https://github.com/agentica-lang/packages/tree/main/dock).

## How it is built

Each connection has its own tasks. All of them talk to one room, an actor that owns the level and the list of players. The design notes ([docs/design.md](https://github.com/agentica-lang/agentica-cube/blob/main/docs/design.md)) give the reasons, and these are the ones that matter for the numbers.

- **One room.** A join must read the level and register for later changes in one step, and one mailbox gives that order for free. Deciding who gets which packet is pure code; the room only sends, and encodes a broadcast once.
- **The level is an immutable value.** A snapshot costs nothing and nobody changes it under a reader. Setting one byte of a flat 4 MiB array would copy it, so the level is a map of rows of 256 blocks: 100,000 edits took about 0.27 s, and joining the rows in wire order about 9 ms.
- **A join gets one shared snapshot.** It is compressed once, and a join also gets the final state of each block changed since: not a log, so what is kept is bounded. After 512 changed blocks a task makes a new snapshot outside the room. Before this, each join compressed the level again: 100 players at once took 3.9 s of CPU, and now take 0.25 s.
- **Poses are collected and sent every 50 ms.** What may be dropped, and what may not, is in the table below.
- **Saving is a task apart.** Only the rows that changed are saved, so the room never waits for the disk.

![Horizontal bars of the CPU of the server when 100 players join at once: 3.9 seconds before the shared snapshot, 0.25 seconds after.](cube-snapshot-before-after.svg)

*CPU time of the server when 100 players join at once: 3.9 s before the shared snapshot, 0.25 s after. That is about 16 times less CPU, or 94% less (both numbers are rounded).*

What the room may drop, and what it may not:

| What | May it be dropped? | What happens |
| --- | --- | --- |
| Poses | Yes | They are collected and sent every 50 ms, and a pose may be dropped. |
| Edits | No | Never dropped silently: if the room does not take an edit from a player in 5 seconds, the player is disconnected ("server busy"). |
| Chat messages | No | The same rule as the edits. |
| Saving the world | Not applicable | A task apart: only the rows that changed are saved, so the room never waits for the disk. |
| Making a new snapshot | Not applicable | A task apart, outside the room, after 512 changed blocks. |

## How the benchmark measures

`make bench` starts the server as a child process and plays against it over real TCP, each scenario on a fresh server. The players are tasks of the benchmark program, also in Agentica, and they share the machine with the server.

- CPU and memory of the server are read from `/proc` (user and system time, and the peak resident memory), so they are those of the server process alone. This is why it runs on Linux only, and it needs the machine for itself.
- Latency is read from the packets. The sender writes its clock into the packet (a pose has it in its x, an edit in its x and z), and whoever receives the packet reads how long it took. Both clocks are the one of the benchmark process.
- Every scenario is checked: one that does not finish, or measures nothing, fails the run. Every edit must reach every other player of the load. The run also warns when the players sent less than 95% of their packets, or when server and players used too much of the CPU, because then the machine and not the server set the limit.
- Players that move or edit send 20 packets a second, under the 100 a second that the server accepts.
- Each scenario runs 3 times, and the table has the median.

The machine is a 4-core x86 laptop-class CPU with 12 GB of RAM and an NVMe disk. The world is 256 x 64 x 256. Compare these numbers with each other, not with those of another machine.

## The numbers

"Flat" is a new flat world, and "Classic" is a world from the seed, made with the ClassiCube generator (`--generator classic`).

### Joining

The time from the connection until the player has the level. With 20 and 100 players, they all connect at once.

| Scenario | Metric | Flat | Classic |
| --- | --- | ---: | ---: |
| 1 player joins | time to get the level (ms) | 1 | 2 |
| 20 join at once | time to get the level, median (ms) | 3 | 8 |
| 100 join at once | time to get the level, median (ms) | 51 | 66 |
| | time to get the level, slowest (ms) | 70 | 89 |
| | CPU of the server (ms) | 240 | 260 |
| | peak memory (MiB) | 57 | 83 |

![Horizontal bars of the time to get the level, in milliseconds, for a flat and a classic world, with 1, 20 and 100 players joining at once.](cube-join-time.svg)

*Time to get the level, in ms (median of 3 runs), and the slowest of the 100. With 20 and 100 players, they all connect at once.*

The level is 5 KiB compressed for the flat world and about 196 KB for the classic one. Making the classic world takes about 110 ms. From its start, the server accepts players after about 0.3 s with a new flat world and 0.5 s with a classic one.

### Moving and building

100 players move for 10 seconds, with 20 poses a second each. 20 players make 400 edits a second in total (20 each) for 10 seconds. In the last scenario the same edits go on while 100 more players join, one every 100 ms.

| Scenario | Metric | Flat | Classic |
| --- | --- | ---: | ---: |
| 100 players move, 20 poses a second each | CPU (% of a core) | 38 | 36 |
| | latency p99 (ms) | 54 | 54 |
| | peak memory (MiB) | 82 | 99 |
| 20 players make 400 edits a second in total | CPU (% of a core) | 61 | 53 |
| | latency p99 (ms) | 2 | 2 |
| | peak memory (MiB) | 72 | 92 |
| the same edits while 100 more join, one every 100 ms | CPU (% of a core) | 98 | 112 |
| | latency p99 of the edits (ms) | 5 | 4 |
| | slowest join (ms) | 51 | 39 |

![Horizontal bars of the CPU of the server in percent of one core, for a flat and a classic world, in four scenarios.](cube-cpu-by-scenario.svg)

*CPU of the server, in % of one core: 100% is one core, so 112% is more than one core. The benchmark gives one figure for 100 idle players, under 1%, not one for each world, so it is drawn as one marker.*

![Horizontal bars of the p99 latency in milliseconds, for a flat and a classic world, in three scenarios.](cube-latency-p99.svg)

*Latency p99, in ms. In the last scenario it is the latency of the edits. Poses are sent every 50 ms, so a p99 of 54 ms is that period and a little more.*

![Horizontal bars of the peak memory of the server in MiB, for a flat and a classic world, in three scenarios.](cube-peak-memory.svg)

*Peak memory of the server. It changes a lot between runs, because the collector runs when it runs.*

The tables above have every number of these charts, and the slowest join and the latency of the edits while 100 players join.

More from the same runs:

- 100 idle players cost under 1% of a core.
- Every edit arrived in every run.

## What the numbers mean

- **Joining is cheap.** A crowd of 100 gets the level in about 50 to 70 ms, because they share one snapshot. The 0.25 s of CPU is what is left after the snapshot stopped being compressed for each join.
- **Moving costs a third of a core.** 100 players at 20 poses a second is 2,000 poses a second in, and the server sends each pose to the other players. That is 38% of one core (flat), and the tail latency is the 50 ms tick.
- **Edits are fast, and a join storm does not hurt them.** The p99 of an edit is 2 ms alone and 4 to 5 ms while 100 players join. This last scenario is the busiest one, at 98 to 112% of a core.
- **The terrain costs memory, not time.** The classic level is bigger (about 196 KB on the wire against 5 KiB), so peaks are 17 to 26 MiB higher, and a join takes a few ms more.

With at most 127 players, this leaves room to spare on a laptop that is also running the players.

## Compared with other ClassiCube servers

The benchmark can run two other ClassiCube servers in place of ours, with the same players, the same packet rates and the same checks: [cserver](https://github.com/igor725/cserver), written in C, and [MCGalaxy](https://github.com/ClassiCube/MCGalaxy), written in C#. Each scenario starts a fresh server in a folder of its own, with config files that the benchmark writes. It is the full run: 7 scenarios, 3 runs, the median. A whole run took 2 min 42 s for ours, 4 min 35 s for cserver and 3 min 22 s for MCGalaxy.

```sh
make bench OPTS="--server cserver --server-path CSERVER_BINARY --work SCRATCH"
make bench OPTS="--server mcgalaxy --server-path MCGALAXY_BUILD --dotnet DOTNET --work SCRATCH"
```

### What was compared

- **Versions.** Agentica 0.46.0. cserver at commit `3f561ca` (2024-07-08), built with its `build` script (gcc 14, `-O2`). MCGalaxy 1.9.5.4 at commit `19a83a5` (2026-12-08), its `MCGalaxyCLI_dotnet8` project on .NET 8.0.34 (SDK 8.0.428).
- **The same everything else.** The same machine as above, alone. All three serve a flat world of 256 x 64 x 256 to protocol 7 clients without CPE.
- **The first table is 0.45.2, this one is 0.46.0.** Our numbers differ a little between the two (39 against 51 ms for the median of 100 joins, and so on), from the version and from the noise between runs.
- **.NET 8, not Mono.** MCGalaxy on Mono 6.12 does not take 20 players joining at once: some of them get the level 30 to 60 seconds late, so every scenario with 20 players or more times out. Its threads wait in `GC.WaitForPendingFinalizers`, which MCGalaxy calls after each level it sends. On .NET 8 the same build has no such wait, so the table uses .NET 8.
- **Every player joined and every edit arrived**, in every run of every server, and the players sent all their packets.

### Settings changed so that the load is not cut

- **cserver** (`configs/server.cfg`): `max-players=127`, `max-connections-per-ip=5` (its most), `server-ip=127.0.0.1` and a flat world of 256 x 64 x 256.
- **cserver, the cap of 4 per address.** cserver lets 4 players come from one address (its code clamps the setting to 5), and all the players of the benchmark come from 127.0.0.1. The benchmark builds a small shim, `bench/peer_addr_shim.c`, and loads it into cserver only (`LD_PRELOAD`): it gives each accepted connection its own address (127.x.y.z). A real server, with players from many addresses, does not hit this cap. One side effect: cserver's check of `max-players` counts only the players of the same address, so with the shim it never fires. The benchmark has at most 120 players, under the 127 set, so it changes nothing here.
- **MCGalaxy** (`properties/server.properties`): `verify-names=false`, `block-spam-check=false`, `ip-spam-check=false`, `max-players=127`, `max-guests=127`, `listen-ip=127.0.0.1`, and `position-interval=50`, our tick (its default is 100). `check-updates=false`, and its heartbeat goes to a closed local port, so that nothing leaves the machine.
- **MCGalaxy, so that every edit is a change sent to all.** Guests may place bedrock, water and lava, each player of the benchmark reaches 256 blocks (its default is 5), and the level has no grass growth and no physics. `text/welcome.txt` exists before the start, because on a fresh server the players joining together race to create it, and the losers' joins stall. The level is made once by its own generator and copied into each run.
- **The world.** Our server keeps its world in memory (`--world :memory:`). The others keep theirs on disk as they do: MCGalaxy writes its database of block changes and the level, and cserver saves at its stop. None of the three starts child processes, so `/proc` of the server's process covers it whole.
- **Poses.** Ours sends them every 50 ms, and MCGalaxy does too (set so). cserver sends each pose at once, so its players got every pose (1.98 million in 10 s), and about 1.9 million from the other two.

### The table

| Scenario | Metric | Agentica | cserver | MCGalaxy |
| --- | --- | ---: | ---: | ---: |
| 1 player joins | time to get the level (ms) | 1 | 197 | 62 |
| | peak memory (MiB) | 57 | 6 | 69 |
| 20 join at once | time to get the level, median (ms) | 5 | 4456 | 354 |
| 100 join at once | time to get the level, median (ms) | 39 | 7772 | 988 |
| | time to get the level, slowest (ms) | 54 | 7775 | 2934 |
| | CPU of the server (ms) | 230 | 4110 | 4430 |
| | peak memory (MiB) | 57 | 36 | 80 |
| 100 players move, 20 poses a second each | CPU (% of a core) | 36 | 10 | 44 |
| | latency p99 (ms) | 54 | 49 | 53 |
| | peak memory (MiB) | 82 | 38 | 79 |
| 20 players make 400 edits a second in total | CPU (% of a core) | 62 | 2 | 25 |
| | latency p99 (ms) | 1 | 47 | 42 |
| | peak memory (MiB) | 67 | 12 | 75 |
| 100 idle players | CPU (% of a core) | 0 | 4 | 3 |
| the same edits while 100 more join, one every 100 ms | CPU (% of a core) | 105 | 37 | 90 |
| | latency p99 of the edits (ms) | 2 | 63 | 40 |
| | time to get the level, median of the joiners (ms) | 1 | 5342 | 32 |
| | peak memory (MiB) | 99 | 25 | 81 |

![Horizontal bars, on a log scale, of the time to get the level in milliseconds for Agentica, cserver and MCGalaxy, with 20 and 100 players joining at once.](cube-compare-join-time.svg)

*Time to get the level, in ms (median of 3 runs), and the slowest of the 100. The axis is logarithmic, because the values go from 5 ms to 7775 ms: a linear axis would leave the shortest bars invisible. Each bar starts at 1 ms and its length is proportional to the logarithm of the value, so a bar twice as long is not twice the time. Read the numbers at the tips.*

![Horizontal bars of the CPU of the server in percent of one core for Agentica, cserver and MCGalaxy, in four scenarios.](cube-compare-cpu.svg)

*CPU of the server, in % of one core, on a linear axis. Agentica's 100 idle players round to 0 in this run (the first table said under 1%), so it has no bar.*

![Horizontal bars of the p99 latency of the edits in milliseconds for Agentica, cserver and MCGalaxy, in two scenarios.](cube-compare-latency-p99.svg)

*Latency p99 of the edits, in ms, on a linear axis. The p99 of the poses is in the table: 54, 49 and 53 ms.*

![Horizontal bars of the peak memory of the server in MiB for Agentica, cserver and MCGalaxy, in five scenarios.](cube-compare-peak-memory.svg)

*Peak memory of the server, on a linear axis. As before, it changes a lot between runs, because the collector runs when it runs.*

![Horizontal bars of the CPU time of the server in milliseconds when 100 players join at once, for Agentica, cserver and MCGalaxy.](cube-compare-join-cpu.svg)

*CPU time of the server when 100 players join at once, in ms, on a linear axis: 230, 4110 and 4430.*

### How to read it

- **Agentica is far ahead on joins and on the latency of edits.** 100 players get the level in 39 ms (median) against 988 ms for MCGalaxy and 7772 ms for cserver, and an edit has a p99 of 1 to 2 ms against 40 to 63 ms for the others. While 100 players join, the median joiner of ours waits 1 ms, MCGalaxy's 32 ms and cserver's 5342 ms.
- **cserver uses much less CPU and memory when the load is steady.** With 100 players moving it takes 10% of a core against 36% and 44%; with the edits, 2% against 62% and 25%. Its peak memory is 6 to 38 MiB in every scenario, the lowest of the three. This is what a small C program with one loop does well.
- **cserver uses much more CPU for the joins.** 100 joins cost it 4110 ms of CPU, against 230 ms for ours. The reason is in its design: one loop does its work, then sleeps 7 ms (1000/128). A turn accepts one connection (about 0.8 s for 100) and gives each joining player a slice of the turn to compress its level (`src/client.c`, lines 978-982). With more than 7 joiners the slice is 0 ms, so a player gets one chunk of 10 KiB of the level per turn, about 410 turns for 4 MiB. The level is compressed once for each joiner, which is also where the CPU goes. Its CPU is low only in the steady rows (moves, edits, idle). Ours compresses the level once and shares it.
- **MCGalaxy is close to Agentica on CPU and memory.** 44% against 36% for moves, 25% against 62% for edits, 90% against 105% while the joins go on, and 80 against 57 MiB for 100 joins. It is lower than ours with the edits. It spends 4430 ms of CPU on 100 joins, and it runs a full collection of its memory for each level it sends (the benchmark does not say how much of the CPU that is).
- **Why cserver's edit p99 is about 47 ms.** cserver never sets `TCP_NODELAY`, so the kernel holds its small packets until the client acknowledges the last ones (Nagle's algorithm). With the shim also setting it, its edit latency p99 fell from 49 to 15 ms in a one-run check. The table is without it.

### What the comparison does not show

A real network and real clients; CPE clients; MCGalaxy's other features under load (commands, physics, games); servers tuned by hand beyond the settings above; sessions of hours; and other machines. The players and the server share the machine, and cserver's numbers include the shim.

## Limits and what is next

Not measured: how long a burst of joins holds up the room, one stalled client among many, sessions of hours, a real network. The numbers are of one machine, with the players on the same machine.

The server has known limits ([docs/limits.md](https://github.com/agentica-lang/agentica-cube/blob/main/docs/limits.md)):

- At most 127 players, because of the ids of the protocol.
- No passwords, and no limit of connections for each address. The server listens only on your machine unless you pass `--host 0.0.0.0`, and then anybody who reaches the port can join and build.
- A crash loses the edits since the last save, 5 seconds by default.
- Water and lava do not flow, and there are no commands.

**Update, December 17:** two of the three things the benchmark named as could be faster are now done ([agentica-cube#24](https://github.com/agentica-lang/agentica-cube/pull/24)), plus a third of the same kind. Each row is a full run after that change, on the same machine and Agentica 0.46.0. The first row is the comparison above. CPU is the median of 3 runs, with their range.

| After | 100 players move: CPU (% of a core) | VM steps of the server (profile) |
|---|---:|---:|
| the comparison above | 36 | |
| the tick joins the poses once, and a mover gets the bytes before and after its own | 33 (30–35) | 29.1 million |
| the numbers of a packet are read by index, not through `std/binary` | 32 (31–34) | 24.8 million |
| they are written the same way, and a pose packet is one list of its 10 bytes | 32 (27–33) | 23.3 million |

- **Sending the poses:** the tick used to filter the list of poses once for each player, a third of the steps, and that cost grew with the square of the players. It is now 2%.
- **Reading and writing:** reading a pose went from a fifth of the steps to 6%, and writing the pose packets from 13% to 7%.
- **The CPU gain is small**, near the noise between runs. At this load most of the CPU is outside the VM's steps: native calls, the garbage collector, system calls and the outbox of each connection. Latency and memory are within noise. The tables above are from before these changes.

We also tried pub/sub for the poses: each player's task kept the latest pose of every other player and sent them every X ms. It cost more, 83% of a core with X = 50 ms and 112% with X = 25 ms, because each of the 100 tasks still read the poses of all the others, and 100 timers cost 11% with nobody moving. It was not kept.

Left: each edit is one send for each player. Gathering those of a tick would save much of that CPU, and cost up to 50 ms of latency.

The ideas for the server, in no order and none decided: the Classic Protocol Extensions (CPE), accounts and the public server list, the web client, a RocksDB store, commands and operators, water that flows, several worlds and backups.

The comparison with a ClassiCube server in C and one in C# is done (above). Ideas for the benchmark. They are ideas, not plans, and nothing in them is measured yet:

- A long run, of hours.
- Several worlds, each with its own room actor, to see how the VM uses several cores.
- GC and scheduler metrics in the benchmark.

## Run it yourself

You need `make`, the system SQLite (`libsqlite3.so.0`) and [Agentica 0.45.2](https://github.com/agentica-lang/agentica/releases/tag/0.45.2) on your `PATH`.

```sh
git clone https://github.com/agentica-lang/agentica-cube
cd agentica-cube
make install
make run
```

In ClassiCube choose **Direct connect** and enter `127.0.0.1:25565`, any username and an empty mppass. For a world with terrain (this needs a C compiler):

```sh
make run OPTS="--generator classic --seed 2 --world hills.db"
```

To measure it on your machine, stop what else you can and run:

```sh
make bench
```

It takes a while: 7 scenarios, 3 runs each, and the table has the median, the least and the most of each metric. `make bench OPTS="--help"` lists the options, among them `--only`, `--runs`, `--generator classic` and `--profile FILE`. `make bench-smoke` is a short check with few players that fails when a scenario does not finish or measures nothing.

## Links

- [agentica-cube](https://github.com/agentica-lang/agentica-cube), the server
- [docs/benchmarks.md](https://github.com/agentica-lang/agentica-cube/blob/main/docs/benchmarks.md), the numbers and the method
- [docs/design.md](https://github.com/agentica-lang/agentica-cube/blob/main/docs/design.md) and [docs/limits.md](https://github.com/agentica-lang/agentica-cube/blob/main/docs/limits.md)
- [Agentica 0.45.2](https://github.com/agentica-lang/agentica/releases/tag/0.45.2), the release the numbers were measured on
- [ClassiCube](https://www.classicube.net/), the game and the client
- [cserver](https://github.com/igor725/cserver) and [MCGalaxy](https://github.com/ClassiCube/MCGalaxy), the two servers of the comparison
- [agentica-db](https://github.com/agentica-lang/agentica-db)
