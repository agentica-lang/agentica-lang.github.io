---
title: Faster decode per client for Qwen3-8B on AWS Inferentia2, in Agentica
description: Qwen3-8B on one Inferentia2 chip, with FP8 weights and a decode lane, gives 37 tokens per second to one client, and 799 in total at 64 clients. The BF16 start was 25.8 and 477. Numbers and limits.
date: 2026-12-05T19:00:00Z
draft: false
tags: [performance, ml, aws, inferentia]
---

This post is about how fast one client gets its tokens from a language model. Decode is the step that makes one new token for each sequence. A client is one stream of requests. We ran Qwen3-8B on one `inf2.8xlarge` instance, with the ML library of [Agentica](https://www.agentica-lang.com/agentica/). The instance has one Inferentia2 chip with 2 NeuronCores and 820 GB/s of memory bandwidth. The model runs split over both cores, through XLA and PJRT, compiled with neuronx-cc 2.29.

The work went in two steps: FP8 weights, then a decode lane that keeps steps in flight. This post shows the numbers, how the time was split, and what is still open. Each row of a table is one run.

## Where the time goes

At one client, the BF16 model took 38 ms per step. That is 25.8 tokens per second.

With FP8 weights the step was 32.3 ms. We took a runtime trace of 66 steps to split it:

- The device was busy for 25.3 ms.
- The host gap, from the end of one device run to the start of the next, was 6.9 ms. About 2.2 ms of it was the runtime reading and writing tensors. About 4.5 ms was the host doing nothing in the runtime.
- The collectives took under 1 ms.

The model has about 8.2 GB of weights. Reading them once at 820 GB/s takes about 10 ms, so the device was at about 2.5 times that floor. The host gap was about a fifth of the step. These two parts were the target.

## Step 1: FP8 weights

The projections of the model (attention and MLP) are stored as FP8 E4M3. Each output channel has one F32 scale, the absolute maximum divided by 240. The graph turns a weight into BF16 right before its dot product and applies the scale to the result. The embedding, the output head, the norms and the KV cache stay in BF16.

neuronx-cc rejected the `F8E4M3FN` type on this chip, so the E4M3 type with a maximum of 240 is used. An earlier version that widened the weights to F32 before the dot ran at 92 ms per step.

| Clients | BF16 tokens/s | FP8 tokens/s |
|---:|---:|---:|
| 1 | 25.8 | 31.7 |
| 8 | 160 | 184 |
| 32 | 355 | 433 |
| 64 | 477 | 533 |

The greedy ids over 24 tokens were the same as BF16, with no failed requests. The FP8 change is [ml pull request 608](https://github.com/agentica-lang/ml/pull/608).

## Step 2: a decode lane

The lane has three parts. All of them are in the ML library.

- **A pure core.** `DecodeCore.step(state, event)` returns the new state and a list of actions. It does no I/O. Its rules are checked by tests over fixed scripts and random runs with a fake device. It costs 5 to 18 µs of VM time per step. A small loop runs the actions against the device and the token sink.
- **Calls that start and wait apart.** The PJRT calls are split into a start and a wait, for both runs and reads. Two steps can be in flight at once (the depth is 2 by default). The next token is picked on the device, so a greedy step uploads nothing.
- **A slot lane.** With several clients, the server keeps a slot cache with one slot per row, in the style of the persistent batch of vLLM. The state of every slot stays on the device. A steady round uploads nothing and reads back one vector of ids.

On the XLA CPU plugin, the host cost per token fell from 919 to 235 µs for one client, from 398 to 76 µs for four, and from 207 to 32 µs for sixteen. The uploads per token fell from 4.0 to 0.075 for one client. These are host numbers from the CPU plugin, not from the chip. The slot lane is [ml pull request 612](https://github.com/agentica-lang/ml/pull/612). The pure core and the pipelined lane are [pull request 610](https://github.com/agentica-lang/ml/pull/610), and the lane in the server is [pull request 611](https://github.com/agentica-lang/ml/pull/611).

## Results on the chip

The runs used the ML library at commit `30c0141`, with Agentica 0.41.0. The server ran with FP8 weights, split over 2 cores, and these flags:

```sh
agentica src/server.agc --model <model-dir> --backend xla --weights fp8 \
  --split 2 --max-active 64 --max-batch 64 --warm-context 512 --max-pending 64
```

The lane-off run was the same server with `AGENTICA_ML_LANE=0`. A load script started all clients together and took the token counts from the server's usage. The token gap is the gap between text chunks. A chunk can hold zero or several tokens, so the gap is a proxy.

| Clients | Tokens/s, lane on | Tokens/s, lane off | Per client, on | Per client, off | Token gap ms, on | Token gap ms, off | TTFT ms, on | TTFT ms, off |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 37.1 | 30.0 | 37.6 | 30.3 | 26.5 | 33.0 | 70 | 71 |
| 8 | 237 | 196 | 31.8 | 25.5 | 30.7 | 37.7 | 311 | 228 |
| 32 | 652 | 490 | 23.0 | 16.7 | 37.1 | 53.1 | 760 | 759 |
| 64 | 799 | 598 | 14.7 | 10.5 | 56.1 | 84.9 | 1565 | 1515 |

The "per client" column is the median over the clients of one run. TTFT is the time to the first text chunk.

With the lane on, the total is 21% to 34% higher. Each client gets 24% to 40% more tokens per second. At one client the token gap fell by 6.5 ms.

Against the BF16 start, the two steps add up. At one client, 25.8 became 37.1 tokens per second, which is 44% more. At 64 clients, the total went from 477 to 799, which is 67% more. The FP8 step alone gave 23% at one client, and the lane gave 24% more. The BF16 numbers come from the earlier run in pull request 608, before the lane, and were not run again.

The lane-off run at one client gave 30.0 tokens per second, while the earlier FP8 run gave 31.7. We did not measure how much one run varies from the next.

## Limits

- **BF16 does not fit during warm-up yet.** Warm-up starts every job at once, and the device ran out of HBM. The allocation that failed was a 64 MiB contiguous scratchpad. Until that is fixed, BF16 cannot be measured again with the lane. A fix is in progress.
- **Time to first token is worse at 8 clients.** With the lane on, the time to the first text chunk was 311 ms, against 228 ms with the lane off. A new client drains the lane first: the ids in flight are settled, and the rows go back to plain steps.
- **The lane picks greedily.** Sampled decoding does not use the slot lane yet.
- **We did not measure depths 1 and 3 on the chip.** On the CPU plugin, depths 1 and 2 are within noise.
- **We did not check whether the Neuron plugin runs a call in the background.** So the gain is measured end to end. It is not split by cause.
- **We did not profile the lane run.** Before the lane, the device took 25.3 of the 32.3 ms. The token gap is now 26.5 ms at one client, so most of what is left is probably on the device. That is not measured.

## Headroom

Reading the weights alone sets a floor of about 10 ms per token, which is about 100 tokens per second for one client. At 37 tokens per second we are at about 37% of that bandwidth.

The next steps, all open in the ML repository:

- FP8 times FP8 matrix products, as an opt-in ([issue 609](https://github.com/agentica-lang/ml/issues/609)).
- Admitting a new client without a drain, with a small scatter step instead.
- Speculative decoding with a small draft model ([issue 603](https://github.com/agentica-lang/ml/issues/603)).
- NKI kernels, and more chips.
