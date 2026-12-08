---
title: Faster decode per client for Qwen3-8B on AWS Inferentia2, in Agentica
description: "Qwen3-8B on one Inferentia2 chip: up to 45 tokens per second for one client with a draft model, and 799 in total at 64 clients without one."
date: 2026-12-05T19:00:00Z
lastmod: 2026-12-08T09:00:00Z
draft: false
tags: [performance, ml, aws, inferentia]
---

*Updated 2026-12-08: speculative decoding results.*

This post is about how fast one client gets its tokens from a language model. Decode is the step that makes one new token for each sequence. A client is one stream of requests. We ran Qwen3-8B on one `inf2.8xlarge` instance, with the [ml library](https://github.com/agentica-lang/ml) of [Agentica](https://www.agentica-lang.com/agentica/). The instance has one Inferentia2 chip. The chip has 2 NeuronCores, which are its compute cores, and 820 GB/s of memory bandwidth, as [the Neuron architecture guide](https://awsdocs-neuron.readthedocs-hosted.com/en/latest/nki/guides/architecture/trainium_inferentia2_arch.html) states. The model runs split over both cores, through XLA, the compiler, and PJRT, the runtime API that runs its programs. The compiler is neuronx-cc 2.29.

The work went in three steps: FP8 weights, then a decode lane that keeps steps in flight, then a small draft model that guesses tokens ahead. This post shows the numbers, how the time was split, and what is still open. Each row of a table is one run, except where the text says otherwise.

## Where the time goes

At one client, one BF16 step took 38 ms (median). The run gave 25.8 tokens per second.

A runtime trace of 66 steps split the FP8 step, which was 32.3 ms. These numbers come from an earlier build, before the lane, with FP8 weights. The server's own step counter read 31 ms for the same steps.

- The device was busy for 25.3 ms.
- The host gap, from the end of one device run to the start of the next, was 6.9 ms. About 2.2 ms of it was the runtime reading and writing tensors. About 4.5 ms was host work outside the Neuron runtime: PJRT calls, the foreign function interface and the Agentica VM. The trace cannot split that part further.
- The collectives, the transfers between the two cores, took under 1 ms.

A decode step reads about 8.2 GB of weights. Reading them once at 820 GB/s takes about 10 ms, so the device was at about 2.5 times that floor. The host gap was about a fifth of the step. These two parts were the target.

## Step 1: FP8 weights

The projections of the model (attention and MLP) are stored as FP8 E4M3, an 8-bit float format. Each output channel has one F32 scale, the absolute maximum divided by 240. The graph turns a weight into BF16 right before its dot product and applies the scale to the result. The norms stay F32. The embedding, the output head and the KV cache, which holds the keys and values of past tokens, stay BF16.

neuronx-cc rejected the `F8E4M3FN` type on this chip, so the E4M3 type with a maximum of 240 is used. An earlier version that widened the weights to F32 before the dot ran at 92 ms per step.

| Clients | BF16 tokens/s | FP8 tokens/s |
|---:|---:|---:|
| 1 | 25.8 | 31.7 |
| 8 | 160 | 184 |
| 32 | 355 | 433 |
| 64 | 477 | 533 |

The greedy ids over 24 tokens were the same as BF16, with no failed requests. Greedy means the model picks the most likely token at each step. The FP8 change is [pull request 608](https://github.com/agentica-lang/ml/pull/608).

## Step 2: a decode lane

The lane has three parts. All of them are in the ml library.

- **A pure core.** `DecodeCore.step(state, event)` returns the new state and a list of actions. It does no I/O. Its rules are checked by tests over fixed scripts and random runs with a fake device. It costs 5 to 18 µs of VM time per step. A small loop runs the actions against the device and the token sink.
- **Calls that start and wait apart.** The PJRT calls are split into a start and a wait, for both runs and reads. Two steps can be in flight at once (the depth is 2 by default). The next token is picked on the device, so a greedy step uploads nothing.
- **A slot lane.** With several clients, the server keeps a slot cache, one slot per client row, in the style of the persistent batch of vLLM. A persistent batch keeps the state of the rows in memory across steps. Here the state of every slot stays on the device. A steady round uploads nothing and reads back one vector of ids.

On the XLA CPU plugin, the host cost per token fell from 919 to 235 µs for one client, from 398 to 76 µs for four, and from 207 to 32 µs for sixteen. The numbers are the best of 3 runs on a loaded machine, about ±30%. The uploads per token fell from 4.0 to 0.075 for one client. These are host numbers from the CPU plugin, not from the chip. The slot lane is [pull request 612](https://github.com/agentica-lang/ml/pull/612). The pure core and the pipelined lane are [pull request 610](https://github.com/agentica-lang/ml/pull/610), and the lane in the server is [pull request 611](https://github.com/agentica-lang/ml/pull/611).

## Results on the chip

The runs used the ml library at commit `30c0141`, with Agentica 0.41.0. The server ran with FP8 weights, split over 2 cores, and these flags:

```sh
agentica src/server.agc --model <model-dir> --backend xla --weights fp8 \
  --split 2 --max-active 64 --max-batch 64 --warm-context 512 --max-pending 64
```

The lane-off run was the same server with `AGENTICA_ML_LANE=0`. Each request had the same one-paragraph prompt (47 words) and asked for up to 128 new tokens, with greedy decoding. A load script started all clients together and took the token counts from the server's usage.

A streamed text chunk stands in for a token. A chunk can hold zero or several tokens, so the chunk gap, the time between chunks, is a proxy for the time between tokens. TTFT is the time to the first text chunk, a proxy for the time to the first token.

| Clients | Tokens/s, lane on | Tokens/s, lane off | Per client, on | Per client, off | Chunk gap ms, on | Chunk gap ms, off | TTFT ms, on | TTFT ms, off |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 37.1 | 30.0 | 37.6 | 30.3 | 26.5 | 33.0 | 70 | 71 |
| 8 | 237 | 196 | 31.8 | 25.5 | 30.7 | 37.7 | 311 | 228 |
| 32 | 652 | 490 | 23.0 | 16.7 | 37.1 | 53.1 | 760 | 759 |
| 64 | 799 | 598 | 14.7 | 10.5 | 56.1 | 84.9 | 1565 | 1515 |

The "per client" column is the median over the clients of one run.

With the lane on, the total is 21% to 34% higher. Each client gets 24% to 40% more tokens per second. At one client the chunk gap fell by 6.5 ms.

The two steps add up against the BF16 start. At one client, 25.8 became 37.1 tokens per second, which is 44% more. At 64 clients, the total went from 477 to 799, which is about 67% more. The FP8 step alone gave 23% at one client. The lane gave 17% more over that FP8 run (31.7 to 37.1), and 24% over the lane-off run of the same server (30.0 to 37.1). The BF16 and FP8 numbers come from the earlier run in pull request 608, before the lane, and were not run again. A third step, a draft model, follows below.

Some spread between runs is measured. Earlier lane-on runs of the same server, before the `--max-pending` flag, gave 37.37 and 37.08 tokens per second at one client, about 1% apart. At 8 clients they gave 241.7 and 237.5, about 2% apart. The earlier FP8 rounds in the profile ranged from 29.4 to 31.7 tokens per second at one client, about 7%. The 32-client and 64-client figures rest on one run each.

## Step 3: speculative decoding with a draft model

Speculative decoding makes one client faster. A small model, the draft, guesses the next few tokens. The big model, the target, then checks all the guesses in one step, the verify step. The guesses that match what the target would pick are kept, so one target step can give several tokens. The draft is Qwen3-0.6B, with 0.6 billion parameters, against 8 billion for the target. The accept rate is the share of the draft's guesses that the target keeps. Over the four measurements below it was about 0.58.

[Pull request 623](https://github.com/agentica-lang/ml/pull/623) refactored the cache of each sequence, in `kv_cache.agc`. [Pull request 624](https://github.com/agentica-lang/ml/pull/624) made a draft round compile nothing once warm, and [pull request 625](https://github.com/agentica-lang/ml/pull/625) warms only the programs a draft round can use. Warm-up is the compile of the programs before the first request. [Pull request 626](https://github.com/agentica-lang/ml/pull/626) made the draft work with `--split 2`, with the draft on the first core.

The first run used one NeuronCore, with no split. It is not comparable to the split runs. The server had 2 slots, a warm-up context of 256 tokens, and the FP8 draft.

| Load | Without draft | With draft | Ratio |
|---|---:|---:|---:|
| prose, 1 client | 16.0 | 30.3–31.2 | 1.9× |
| code, 1 client | 16.0 | 35.3 | 2.2× |
| prose or code, 2 clients | 19.5 | 19.5 | 1.0× |

At one client the draft gave 1.9 to 2.2 times the speed, and with greedy decoding the text was the same as the target alone. Only 2 slots fit. With 8 slots and a warm-up context of 512, the start failed: the HBM, the memory of the chip, reached about 17 GB on the core while the verify programs loaded.

The second run split the target over both cores, as in the rest of this post. The draft ran on core 0. The table gives the median client rate (p50). "S" is the split server without a draft. "D" is the split server with the draft.

| Load | S, no draft | D, BF16 draft | D, FP8 draft |
|---|---:|---:|---:|
| prose, 1 client | 37.9 | 40.9 | 42.0 |
| code, 1 client | 37.6 | 43.1 | 44.9 |
| 2 clients | 34.4–34.7 | 33.7–34.3 | – |
| 4 clients | 33.8–34.4 | 33.4–33.7 | – |

At one client, D was 1.08 to 1.19 times S. The 8 slots at a warm-up context of 512 loaded at once. The HBM peak was 9.1 GB on core 0 and 7.5 GB on core 1. No program was compiled while serving, no request failed, and the greedy text was the same as S. The accept rate was 0.57 for prose and 0.60 for code.

A draft step is not cheap next to a split target step. A draft step took 9 to 10 ms on core 0, with BF16 or FP8 weights. A split target step took 26 ms, so a draft step cost about a third of one. On one core the target step took 62 ms. The draft cost was small next to that, which is why the one-core gain was bigger. The verify step took 32 ms, against 26 ms for a plain step. That is 23% more. Part of it is [issue 627](https://github.com/agentica-lang/ml/issues/627): the verify step widens the BF16 KV cache to F32.

Limits of the draft runs:

- **The draft pauses at 2 or more clients.** So the gain is for one client only. It helps single-stream latency, not total throughput. It stays opt-in, with `--draft-weights fp8`, and is not the default.
- **The runs cover 1, 2 and 4 clients.** No run had 8 or 64 clients with the draft.
- **At 4 clients the text can change between runs.** On the code prompt, the split server without a draft gave two different texts from run to run. The draft is paused at 4 clients, so it is not the cause.
- **The start is slow.** A cold start took 25 minutes with the draft, against 11 minutes without it. With a warm compile cache it took 8.4 minutes.
- **The two runs used different ml commits.** Neither is the commit of the table above.

## Limits

- **BF16 cannot be measured again yet.** The Neuron kernel log shows HBM allocation failures during warm-up. A 64 MiB contiguous scratchpad could not be placed at an offset of about 15.9 GB. The same failure happens with the lane off. On the CPU plugin, warm-up runs several jobs at once, and the slot jobs make their own caches, so the peak of live device memory roughly doubles. We think this is the likely cause, but it is not confirmed on Neuron. We are working on it.
- **TTFT is worse with the lane.** At 8 clients it was 311 ms, against 228 ms with the lane off. At 64 clients it was about 3% higher (1565 ms against 1515 ms). A new client drains the lane first: the ids in flight are settled, and the rows go back to plain steps.
- **The lane picks greedily.** Sampled decoding does not use the slot lane yet.
- **We did not measure depths 1 and 3 on the chip.** On the CPU plugin, depths 1 and 2 are within noise.
- **We did not check whether the Neuron plugin runs a call in the background.** So the gain is measured end to end. It is not split by cause.
- **We did not profile the lane run.** Before the lane, the device took 25.3 of the 32.3 ms. The chunk gap is now 26.5 ms at one client, so most of what is left is probably on the device. That is not measured.

## Headroom

Reading the weights alone sets a floor of about 10 ms per token, which is about 100 tokens per second for one client. At 37 tokens per second we are at about 37% of that bandwidth.

For now, the single-stream speed work stops here: about 40 tokens per second for one client is enough for our use. The ideas we did not take further are a cheaper draft round (the draft's guesses as one program, not one step each), the verify step's wider KV cache ([issue 627](https://github.com/agentica-lang/ml/issues/627), closed as not planned), admitting a new client without a drain, and NKI kernels.

FP8 times FP8 matrix products stay an opt-in ([pull request 609](https://github.com/agentica-lang/ml/pull/609)), not the default.

The next work on the chip is a mixture-of-experts model, Qwen3-30B-A3B ([issue 628](https://github.com/agentica-lang/ml/issues/628)), and starting a new node from the compiled-program store. The store holds 380 compiled modules, but a start from it has not been checked yet.
