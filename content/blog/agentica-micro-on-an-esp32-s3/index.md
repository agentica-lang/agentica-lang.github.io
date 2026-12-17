---
title: agentica-micro on an ESP32-S3
description: agentica-micro 0.3.0-beta.1 runs Agentica on an ESP32-S3 badge, with a program that draws on the screen, reads the keyboard and plays a GIF.
date: 2026-12-17T06:47:44Z
draft: false
tags: [vm, micro, embedded]
---

[agentica-micro](https://github.com/agentica-lang/agentica-micro) is the small Rust VM of Agentica: the same bytecode as the C VM, a `no_std` core, reference counting and a bounded heap ([measured against the C VM](/blog/agentica-micro-measured-against-the-c-vm/)). Its [0.3.0-beta.1](https://github.com/agentica-lang/agentica-micro/releases/tag/0.3.0-beta.1) runs it on its first real board: an ESP32-S3 badge, with a program written in Agentica that draws on the screen, reads the keyboard and plays a GIF.

{{< video src="badge-hub.mp4" poster="badge-hub-poster.jpg" width="360" caption="The hub program on the badge: the splash, the menu, the badge info page, the echo test, the spin demo and the GIF." >}}

## The board

The AVM badge (Goatmire Badge rev. v0.2): an ESP32-S3 at 240 MHz, 512 KiB of SRAM, 2 MB of PSRAM, 4 MB of flash, a 320x240 ST7789 screen and a 6x13 matrix keyboard. The USB-C port is the chip's serial console.

The firmware is `crates/adapters/esp32s3`, on `esp-hal` 1.3.0. It embeds one `.agcb` file and runs it:

- **Memory.** The VM gets a fixed 272 KiB heap. Allocations of 32 KiB or more (the screen canvas, the GIF buffers, any large VM allocation) go to the PSRAM, counted apart, so the internal RAM is left to the VM and small buffers.
- **Output.** A program's output goes to the USB serial console. At the end a line gives the steps, the heap size, the free bytes after load and the elapsed time; then the chip resets and runs the program again.
- **Size.** With the hub program and its GIF, the image is about 750 KB, of the 1,920 KiB of the app partition.

## The hub program

The program in the video is [`fixtures/esp32s3/hub.agc`](https://github.com/agentica-lang/agentica-micro/blob/main/fixtures/esp32s3/hub.agc), about 550 lines of Agentica. A splash, then a menu of four entries per page: the badge info, an echo test, a spin demo drawn frame by frame, and a GIF. A fifth entry quits, and the firmware starts the program again.

The same program runs on the hosted runner, where there is no screen: drawing fails there, and it falls back to a plain text menu on stdin and stdout.

## The Screen module

The program draws through `Screen`, a host module of the board (`boards/esp32s3/screen.agc`). Every call that can fail returns a `Result`, handled with `case` like any other error. Draw mode paints a canvas and `present` shows it:

```agentica
import {Screen} from "boards/esp32s3/screen"

Screen.mode("draw").unwrap!
Screen.rect(0, 0, 320, 240, 0).unwrap!
Screen.line(10, 220, 310, 20, 2047, 2).unwrap!
Screen.text(16, 40, 65504, "HELLO").unwrap!
Screen.present().unwrap!
Screen.mode("text").unwrap!
```

The GIF plays frame by frame: `next` gives the delay of the frame on screen, or -1 when a key stops it or the GIF ends.

```agentica
case Screen.open()
  ok(clip) ->
    delay = Screen.next(clip).unwrap!
    while delay >= 0
      Task.sleep(delay)
      delay = Screen.next(clip).unwrap!
    end
    Screen.close(clip)
  error(_) -> puts("no gif here")
end
```

`Screen.key()` reads the keyboard without waiting: a key byte, or -1. The GIF decoder of the firmware handles palettes, transparency, interlacing and the four disposal modes, and ends the stream instead of panicking on a bad file.

## How fast

The spin demo, a square and a triangle drawn with `Screen.line` from Agentica on each frame, ran at about 29 frames a second, and the GIF at about 6. These are first numbers, measured on the badge during development, before the last review fixes; they are not a benchmark.

## Try it

The [ESP32-S3 badge guide](https://github.com/agentica-lang/agentica-micro/blob/main/site/content/microcontrollers/esp32s3.md) has the toolchain, the build (`just esp32s3`) and, before anything else, how to back up the badge. Flashing replaces the badge's own firmware, so the guide reads the whole flash twice, checks it, writes only the app partition, and says how to restore it. Read it before you flash.

## Links

- [agentica-micro](https://github.com/agentica-lang/agentica-micro) and its [0.3.0-beta.1 release](https://github.com/agentica-lang/agentica-micro/releases/tag/0.3.0-beta.1)
- [The ESP32-S3 badge guide](https://github.com/agentica-lang/agentica-micro/blob/main/site/content/microcontrollers/esp32s3.md)
- [agentica-micro measured against the C VM](/blog/agentica-micro-measured-against-the-c-vm/)
