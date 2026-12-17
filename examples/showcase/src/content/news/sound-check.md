---
title: Inside the sound check
date: 2026-12-08
summary: How Grace tunes a field of 9,000 people.
author: grace
tags: [behind-the-scenes, sound]
---
The Main Event has forty-eight speaker boxes, and every one of them gets checked by ear.

## The delay towers

Sound travels about 343 metres a second, so the towers halfway back are delayed to match:

```js title="delay.js" {3}
const SPEED_OF_SOUND = 343; // m/s
function towerDelay(distanceMetres) {
  return (distanceMetres / SPEED_OF_SOUND) * 1000; // milliseconds
}
```

## The rule

If the front row can't feel it and the back row can't hear it, it isn't done.
