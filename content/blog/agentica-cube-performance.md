---
title: agentica-cube, a ClassiCube server in Agentica, measured
description: agentica-cube is a ClassiCube server written in Agentica. 100 players join a flat world in 51 ms (median) and move at 38% of one core. Design, numbers, limits.
date: 2026-12-16T12:00:00Z
draft: false
tags: [performance, benchmark, networking, agentica-db]
---

[agentica-cube](https://github.com/agentica-lang/agentica-cube) is a [ClassiCube](https://www.classicube.net/) server written in Agentica. You join with the ClassiCube client (version 0.30 of the classic protocol, protocol 7), build with your friends and chat. It was written to show what Agentica can do for networking: many connections, each with its own tasks, around one shared world.

The project is independent. It is not affiliated with or endorsed by ClassiCube.

This post says how the server is built, what its benchmark measures, the numbers, and what they do and do not tell. The numbers come from [docs/benchmarks.md](https://github.com/agentica-lang/agentica-cube/blob/main/docs/benchmarks.md) of the repository, on Agentica [0.45.2](https://github.com/agentica-lang/agentica/releases/tag/0.45.2).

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
- **Poses are collected and sent every 50 ms.** A pose may be dropped, an edit or a chat message never: if the room does not take it in 5 seconds, the player is disconnected ("server busy").
- **Saving is a task apart.** Only the rows that changed are saved, so the room never waits for the disk.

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

More from the same runs:

- 100 idle players cost under 1% of a core.
- Every edit arrived in every run.
- Poses are sent every 50 ms, which is their latency: the p99 of 54 ms is that period and a little more.
- Memory changes a lot between runs: the collector runs when it runs.

## What the numbers mean

- **Joining is cheap.** A crowd of 100 gets the level in about 50 to 70 ms, because they share one snapshot. The 0.25 s of CPU is what is left after the snapshot stopped being compressed for each join.
- **Moving costs a third of a core.** 100 players at 20 poses a second is 2,000 poses a second in, and the server sends each pose to the other players. That is 38% of one core (flat), and the tail latency is the 50 ms tick.
- **Edits are fast, and a join storm does not hurt them.** The p99 of an edit is 2 ms alone and 4 to 5 ms while 100 players join. This last scenario is the busiest one, at 98 to 112% of a core.
- **The terrain costs memory, not time.** The classic level is bigger (about 196 KB on the wire against 5 KiB), so peaks are 17 to 26 MiB higher, and a join takes a few ms more.

With at most 127 players, this leaves room to spare on a laptop that is also running the players.

## Limits and what is next

Not measured: how long a burst of joins holds up the room, one stalled client among many, sessions of hours, a real network. The numbers are of one machine, with the players on the same machine.

The server has known limits ([docs/limits.md](https://github.com/agentica-lang/agentica-cube/blob/main/docs/limits.md)):

- At most 127 players, because of the ids of the protocol.
- No passwords, and no limit of connections for each address. The server listens only on your machine unless you pass `--host 0.0.0.0`, and then anybody who reaches the port can join and build.
- A crash loses the edits since the last save, 5 seconds by default.
- Water and lava do not flow, and there are no commands.

The benchmark names three things that could be faster. They are not done, because with at most 127 players there is room to spare:

1. `Crowds.poses_for` filters the list of poses once for each player, about a third of the steps of a profile with 100 players moving. Joining them once, and leaving out each player's own 10 bytes, would stop the cost from growing with the square of the players.
2. `decode_pose` reads each number through `Binary.read_i16_be`, a fifth of the steps. Reading the two bytes directly would be cheaper.
3. Each edit is one send for each player. Gathering those of a tick would save much of that CPU, and cost up to 50 ms of latency.

The ideas, in no order and none decided: the Classic Protocol Extensions (CPE), accounts and the public server list, the web client, a RocksDB store, commands and operators, water that flows, several worlds and backups.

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
- [agentica-db](https://github.com/agentica-lang/agentica-db)
