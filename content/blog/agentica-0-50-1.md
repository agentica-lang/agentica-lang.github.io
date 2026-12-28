---
title: Agentica 0.50.1
description: In Agentica 0.50.1 an if with an else at the end of a block gives the block its value, as it does at the end of a function.
date: 2026-12-28T11:44:53Z
draft: false
tags: [release]
---

Agentica 0.50.1 is out. It has one fix, for an `if` at the end of a block, and no breaking changes. The full list is in the [changelog](https://github.com/agentica-lang/agentica/blob/0.50.1/CHANGELOG.md), and the downloads are on the [release page](https://github.com/agentica-lang/agentica/releases/tag/0.50.1). The archive for macOS arm64 is missing for now and will be added later.

## What is fixed

### An `if` that ends a block gives its value

The last expression of a block is its value. A `case` in that place already worked, and so did an `if` with an `else` at the end of a function. At the end of a block the same `if` was an error, `CHECK-UNUSED-VALUE`. Now this program runs:

```agentica
def main() -> Void
  names = ["ana", "bo", "carmen"].map do |name|
    if name.size > 3
      name.upcase
    else
      name
    end
  end

  puts(names.join(", "))
end
```

```output
ana, bo, CARMEN
```

It works where the block must give a value: `map` of a list, `sort_by`, `select`, `reduce`, `Task.map` and others. The `if` can have `elsif`, and it can be inside another `if` or a `case`.

### Where a block may give no value

Some calls also take a block that gives nothing, such as `Task.spawn` and `map` of a range. There a last `if` is still a statement, so that no program changes its meaning in a patch release. Write `return` in every branch:

```agentica
def main() -> Void
  n = 7
  task = Task.spawn do
    if n > 5
      return "big"
    else
      return "small"
    end
  end

  puts(Task.await(task))
end
```

```output
big
```

The help of the error now says this.
