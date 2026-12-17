---
title: FAQ
weight: 4
description: Frequently asked questions about Agentica, the statically typed language for AI agents and humans, and why it is built the way it is.
---

# Frequently Asked Questions

## 1. What is Agentica?

A statically typed, general-purpose programming language designed for AI agents and humans. Simple to write, predictable to execute, and designed with concurrency in mind.

## 2. Why create another programming language?

Because apparently we haven't learned our lesson yet.

More seriously, most programming languages were designed around how humans write software. Agentica also considers how AI agents generate, understand, maintain, and debug it.

Also... repressed desires of writing my own language, for sure.

## 3. Why a VM instead of compiled code?

One does not simply write a compiler.

A VM lets you script quickly, and you only pay for the compilation to bytecode.

Also, to have control over execution, concurrency, memory management, native interoperability, and future optimizations without inheriting another language runtime's design decisions.

## 4. Why isn't the VM written in Rust?

Did you know that SpaceX [rewrote](https://x.com/elonmusk/status/2120088070443655190) their AI inference and RL stack in C/C++?

Whatever, check [agentica-lang/agentica-micro](https://github.com/agentica-lang/agentica-micro) for a less featured VM, but in your beloved Rust (for microcontrollers, WASI and x86/arm64).

## 5. Is Agentica trying to replace Python?

No. Python is perfectly capable of keeping its own performance problems.

Agentica focuses on static correctness, parallelism, simplicity, and predictable execution.

## 6. Why does Agentica look like Ruby?

Because readability is a feature, not a performance bottleneck.

## 7. Why static typing if AI can fix runtime errors?

Because preventing an error is cheaper than asking an AI agent to fix it.

Especially when you're paying per token.

## 8. Why immutable values?

Immutability makes reasoning about concurrent programs easier for both humans and AI agents.

Shared mutable state is a wonderful way to discover bugs that disappear when you try to debug them.

## 9. Does Agentica have a GIL?

No global interpreter lock serializes the execution of all Agentica tasks. Tasks can execute in parallel across multiple CPU cores.

You paid for all those cores. You might as well use them.

## 10. Is Agentica only for building AI agents?

No. You can build web servers, APIs, CLI tools, networking applications, game servers, machine learning tools, and more.

Being designed for AI agents doesn't mean being limited to AI applications.

## 11. Can humans write Agentica?

Yes. Humans are officially supported.

## 12. Is Agentica self-hosted?

The language front end is written in Agentica itself. It compiles programs into bytecode, which is executed by the virtual machine.

We eat our own dog food.

## 13. Can I use existing C or Rust libraries?

Yes. Agentica supports native extensions, allowing developers to reuse existing native libraries rather than reinventing everything.

We are building a programming language, not rebuilding civilization.

## 14. Is Agentica faster than C?

That's not the goal.

The goal is to deliver useful performance without forcing developers or AI agents to manage every low-level detail themselves.

"Make no mistakes", made easier for AI.

## 15. Is Agentica production-ready?

Considering the test suite and the projects for evaluating its performance ([agc-redis-s](https://github.com/agentica-lang/agc-redis-s), [agentica-llama-server](https://github.com/agentica-lang/agentica-llama-server), [agentica-cube](https://github.com/agentica-lang/agentica-cube), ...), I would say yes.

Agentica is actively evolving. Evaluate its maturity against your specific workload, and expect improvements and occasional breaking changes. I don't plan to change the grammar soon, but I say "breaking changes" just in case.

## 16. Does Agentica follow the KISS principle?

Yes. New features should justify their complexity, preferably by reducing complexity somewhere else.

Adding ten ways to do the same thing is not necessarily progress.

## 17. Was Agentica built with AI assistance?

The real question is: does Agentica have any line written by a human? (I'm not going to answer this one, but the original.)

Yes. Building a language designed for AI agents without using AI agents would be a rather interesting missed opportunity.
