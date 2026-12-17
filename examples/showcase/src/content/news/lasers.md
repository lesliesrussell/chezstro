---
title: Lasers, safely
date: 2026-12-10
summary: Kenji on the three-dimensional light show.
author: kenji
tags: [behind-the-scenes, lights]
---
Every beam on the Main Event is mapped before the first guest walks in.

## How it's programmed

The show is a timeline of cues, written as data:

```scheme title="cues.ss" {2}
'((0:00 . (wash "magenta"))
  (0:16 . (sweep "lime" 'left-to-right))
  (0:32 . (strobe 'off)))
```

## What you'll see

Lime and magenta, mostly. It's on brand.
