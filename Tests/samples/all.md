---
title: Everything at once
author: "Rapid Crush, Inc."
tags:
  - tides
  - markdown
---

# Everything at once

An opening paragraph with **bold**, *italic*, ~~struck~~, `code`, a [web link](https://example.com/page), a <kbd>⌘</kbd> key, and words like <path> and <your name> that are not HTML.

![The tide](tide.svg)

## Lists and tasks

- one
- two
  - nested
- three

1. first
2. second

- [x] done task
- [ ] open task

## Tables

| Left | Center | Right |
| :--- | :----: | ----: |
| a    |   b    |     1 |
| c    |   d    |    22 |

### A wide one

| id | kind | what it says about itself | threshold | command | anchor | tier |
|----|------|---------------------------|-----------|---------|--------|------|
| ROW-10 | bash | A long description of what this row is about, long enough to need several lines in a narrow column | under 300 ms | `bash check.sh speed-warm` | derived: instant | build |
| ROW-11 | bash | Another long description that keeps going for a while, so that the column has to be wide to be readable | under 1000 ms | `bash check.sh speed-cold` | derived: instant | build |

## Code

```js
const answer = 42; // a comment
function depth(hour) { return "text" + hour; }
```

```python
def rise(hour):
    return hour * 2  # comment
```

## Alerts

> [!NOTE]
> A note.

> [!TIP]
> A tip.

> [!IMPORTANT]
> Important words.

> [!WARNING]
> A warning.

> [!CAUTION]
> Take care.

> A plain quote.

## Diagrams

```mermaid
flowchart LR
  A[Low water] --> B{Rising?}
  B -->|yes| C[High water]
  B -->|no| A
```

```mermaid
sequenceDiagram
  Moon->>Sea: pull
  Sea-->>Coast: rise
```

```mermaid
gantt
  title A day
  dateFormat HH:mm
  axisFormat %H:%M
  section Tide
  Rising :a1, 06:00, 6h
  Falling :crit, after a1, 6h
```

## Math

Inline $a^2 + b^2 = c^2$ and money: $5 and $10, and `$HOME`.

$$
\int_0^1 x^2\,dx = \frac{1}{3}
$$

## Pictures

![Wide](sub%20folder/wide%20picture.png)

<p align="center">
  <img src="tide.svg" alt="Centered tide" width="300">
</p>

<details>
<summary>More</summary>

Hidden **words** inside.

</details>

## Links

To [another file](other.md#second-part), to [a program](Tool.command), to [a section](#math), and a note.[^1]

[^1]: The note itself.
