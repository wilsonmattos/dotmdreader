# Harbor guide

What a visiting boat needs to know before it comes in: when the water is high enough, what the lights mean, and who opens the gate. The harbor and its numbers are **invented**.

![The tide on a summer morning](tide.svg)

## Tides this week

The gate opens when the gauge shows `2.4 m`. On both sides of high water that leaves about three hours.

| Day       | High water | Gate opens | Depth at the sill |
| :-------- | :--------: | :--------: | ----------------: |
| Monday    |   11:42    |   10:10    |             3.1 m |
| Tuesday   |   12:25    |   10:50    |             3.3 m |
| Wednesday |   13:07    |   11:35    |             3.4 m |

## The gate

One boat at a time. Call the harbor office on channel 12, then follow the lights.

```mermaid
flowchart LR
  A[Call the office] --> B{Over 2.4 m?}
  B -->|yes| C[Gate opens]
  B -->|no| D[Wait at the buoy]
  D --> A
```

How long you have to wait follows from the rise of the water, $h(t) = h_0 + \frac{r}{2}\left(1 - \cos\frac{\pi t}{T}\right)$, or from the script on the harbor's own page:

```python
def minutes_to_wait(gauge, rise_per_hour):
    """How long until the gate can open."""
    missing = max(0, 2.4 - gauge)
    return round(missing / rise_per_hour * 60)
```

## Before you sail

- [x] Read the forecast twice, in the evening and in the morning
- [x] Fill the water tank
- [ ] Tell somebody when you expect to be back

> [!TIP]
> The office closes at six. After that, the gate opens for boats that called before.

| Light | What it means |
| :---- | :------------ |
| Green, steady | Come in |
| Amber, blinking | One boat is still in the lock |

## Berths

Visitors tie up at the long pier, on the side away from the town. Water and power are at every second post.
