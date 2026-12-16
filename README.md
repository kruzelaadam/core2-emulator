# Core 2 emulator

![Browser console: Core 2 segment glass beside the raw LCD matrix](docs/console.png)

Local [Renode](https://renode.io/) model of the Epson S1C31W74 (die mark C31W74201) used in the Suunto Core 2, plus a browser console that draws the segment LCD and the five case buttons. The CPU is a Cortex-M0+. You run it on your own machine. Nothing in this repository phones home, and the console answers only on localhost.

The model is built from the chip manual's memory map and from watching what firmware actually touches: clocks, the watchdog, GPIO, the LCD32B controller, a handful of T16 timers, I2C, the RTC interrupt flags, and the display RAM. It is not a transistor-level copy of the die, and it is not a Suunto product.

Synthetic firmware in `fw/` is included as source and is what the boot test runs. A real watch image is not in this repository. If you already have your own images, the console can load them into the emulated flash. This project does not download firmware and does not ship any.

## What works

Checked on this tree:

- The segment face. Display RAM is decoded the way the LCD32B scans it (duty, frame buffer select, segment and common reversal, contrast and common enables) and drawn as a Core 2 glass: three dot-matrix bands, the mode row, the 120-tick compass and seconds ring, and the icons whose pins are known.
- The five case buttons. Up, next, down, back and lock are active-low inputs on port 2. Click the case, or use the keyboard. Next and back were checked against the setup wizard, up and down are P2.0 and P2.2, and lock is the input the button-lock filter actually passes.
- Clock, watchdog, GPIO and LCD RAM. `tests/boot.robot` boots the synthetic images and checks the magic words, the watchdog reset count, P0.0, and the LCD32B demo pattern.
- Run, pause, single-step, run-for, reset, and a restart of the Renode process, from the console.
- Loading an ELF, or placing your own `.bin` images into the emulated flash at the load address carried in the image header.

Some status glyphs are still unmapped. Their pins are parked outside the scanned segment range, so they stay dark instead of lighting up at random. The words ALTI, BARO, COMP, DIVE and the divider next to them are paint on the glass, not segments.

## What this is not

This is an emulator for research and for writing firmware against the model. It is not an official flasher, not a Suunto SDK, and not affiliated with Suunto or Epson. Trademarks belong to their owners.

A bad image loaded into a real watch can brick it. Nothing here accepts that risk for you. See the disclaimer below before you go anywhere near real hardware.

## How the model is put together

Renode owns the CPU, the NVIC and the mapped memories. One Python peripheral implements the register window at `0x40000000`.

| Region | Address | Size |
| --- | --- | --- |
| Flash | `0x00000000` | 512 KiB |
| QSPI XIP | `0x00080000` | 1 MiB |
| SRAM | `0x20000000` | 128 KiB |
| Display RAM | `0x20200000` | 1 KiB |
| USB RAM | `0x20400000` | 1 KiB |
| Peripherals | `0x40000000` | 12 KiB window |

SRAM is not wiped by the watchdog reset, which matches the silicon the boot test relies on. The watchdog itself is NMI, not a normal IRQ. The internal oscillator follows the chip's frequency field, including the 32.768 kHz oscillator, and the SysTick clock is 8 MHz until firmware changes the clock tree.

Modelled well enough for the stock UI and the synthetic demos:

- Clock generator and system protection key. A lot of registers ignore writes until the key is `0x0096`.
- Watchdog (WDT2), including a reset that comes back into the ROM vector without clearing SRAM.
- GPIO ports. P0.0 is the pin the blink and clock demos toggle.
- LCD32B: clock, timing, power, the two frame buffers, and the scan that turns display RAM into segment and common pins.
- T16 timers that the firmware busy-waits on.
- I2C, including a 24xx512 EEPROM (16-bit address, page writes, erased to `0xFF`) and stand-in sensor answers (pressure, temperature, compass id) so a firmware image that probes the bus does not hang.
- RTC interrupt flags. The model raises the 1-second flag; it does not implement every counter field, because the firmware keeps its own clock off that flag.
- A button backdoor at `0x40002FF0`. A 16-bit write of `(port << 8) | levels` sets the input pins. The console uses it. It is not a silicon register.

UART, USB device, sound and the radio are not modelled. Firmware that truly needs them will sit and wait.

The peripheral script in git is not what Renode loads. `platform/s1c31w74.repl` contains a placeholder filename, because Renode resolves that path from its own process directory (for `renode-test`, that is the Renode install, not the repository) and a checkout path is not always ASCII. `scripts/setup.ps1` and the PHP console copy the script to `%LOCALAPPDATA%\s1c31-tools\runtime\` and write a platform file there with an absolute path. `scripts/run.resc` and `tests/boot.robot` load that generated file. The copy under AppData is disposable. Edit `platform/s1c31w74.py` in the repository, then run the console or `setup.ps1` again so the copy is refreshed.

## The glass

`web/core_glass.js` reads a snapshot of display RAM and of the LCD32B registers.

The matrix on the right is the RAM as the controller scans it. The watch on the left is that pin state, drawn on a Core 2 outline. Dot bands are the firmware's own layout: 49×7, 49×14 and 49×7, plus the single-pixel mode underline. The ring is 120 segments, walked clockwise from just after 12 o'clock, one segment per tick. Hover a segment or a cell to see the SEG and COM. Click a segment, then a cell, to override a mapping; the override stays in this browser's local storage. A cell click with nothing selected flips that RAM bit, which is a poke into the running machine.

## Buttons

| Button | Where | Key | Port bit |
| --- | --- | --- | --- |
| Up | upper right | ↑ | P2.0 |
| Next | right | Enter or → | P2.1 |
| Down | lower right | ↓ | P2.2 |
| Lock | lower left | L | P2.3 |
| Back | left | Backspace or ← | P2.4 |

Pins are active low with pull-ups. The console posts the mask to `api.php?action=buttons`, and the model drives P2 through the backdoor above. Hold is just "down, then up": the UI presses while the pointer or key is down and releases when it goes up.

## Browser console

From the repository root, after setup:

```powershell
php -S 127.0.0.1:8765 -t web
```

Open `http://127.0.0.1:8765`. The page is static HTML plus `api.php`. The API checks `REMOTE_ADDR` and refuses anything that is not `127.0.0.1` or `::1`.

The header talks to a Renode process the PHP side starts itself, on `127.0.0.1:21324`, using the portable Renode at `%LOCALAPPDATA%\s1c31-tools\renode\renode_1.17.0-portable\renode.exe`. The first request creates the machine if it is not already running.

- **Run / Pause / Step / Run for** drive the emulator. Step leaves the CPU in single-step, so Run and Run for put it back to continuous before they let time move. Run for takes milliseconds of virtual time.
- **Real-time** paces virtual time to the host clock. Off means "as fast as the host can go".
- **Reset** reloads the current image. **Restart Renode** kills the process and starts a clean one.
- **Firmware** buttons load the built examples. The upload form takes `.elf`, `.bin` or `.hex` (16 bytes to 2 MiB). A `.bin` whose header carries a load address is placed in a 512 KiB flash image filled with `0xFF`, with `fw/boot0.elf` as stage 0. "boot App" starts the application image. "boot BL1 → App" leaves the stage-0 hint erased so the first bootloader runs. Several `.bin` files can be uploaded together.
- **Peek / Poke** are raw bus reads and writes. **Monitor** sends one line to the Renode monitor and prints the reply. Both are as powerful as the monitor, which is why the API is localhost-only.

The default example is `fw/core_demo.elf`: a Core 2 style face on LCD32B at 1/32 duty, double-buffered, with P0.0 toggling once a second. `blink.elf` only toggles P0.0. `happy.elf` brings up the oscillator, kicks the watchdog, fills LCD RAM and spins. `wdt_reset.elf` lets the watchdog reset the core once and counts boots in SRAM.

Snapshots poll the running machine, so the glass updates while time is moving. Virtual time keeps advancing only while the machine is started.

## Setup

Windows. The script is idempotent.

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1
```

It installs, if they are missing: PHP, Git, the GNU Arm Embedded toolchain, Make, Python 3.12, and Renode 1.17.0 portable under `%LOCALAPPDATA%\s1c31-tools`. Then it builds `fw/`, copies the platform into the runtime directory, and creates `local.properties` from the example if you do not have one.

You need PHP 8.2 or newer to serve the console. The setup script currently pulls PHP 8.4.

Headless, without the browser, from the repository root:

```powershell
renode scripts/run.resc
```

Run that from the repository root. Renode resolves `@` paths from the directory it was started in. The script loads the generated platform and `fw/happy.elf`, then prints PC, the SRAM magic word, P0 and the first display-RAM word.

## Tests

Build first (`make -C fw`, which `setup.ps1` already does), then from the repository root, with Renode's bundled `renode-test` on `PATH`:

```powershell
renode-test tests/boot.robot
```

Three cases:

1. **Clock, watchdog, GPIO, LCD RAM.** `happy.elf` must reach magic `C0FFEE01`, write `0xA55A` to the start of display RAM, and drive P0.0 high, with a live PC.
2. **LCD32B demo.** `core_demo.elf` must fill both frame buffers the way the double-buffered face does, and the LCD clock, timing and display-control registers must match the demo.
3. **Watchdog reset.** `wdt_reset.elf` must come back with magic `C0FFEE02` and a boot count of 2.

`log.html`, `report.html` and `robot_output.xml` are gitignored. They contain absolute paths from the machine that ran the test.

## Images you already have

`local.properties` is gitignored. Copy the example and point it at a directory you unpacked yourself:

```
corium.dir=
corium.images=
```

The same two values can be passed as `CORIUM_UNPACKED` and `CORIUM_IMAGES`. Leave them empty if you only want the synthetic demos. The example file ships empty on purpose.

Do not commit images, dumps, keys, or `local.properties`. `.gitignore` already excludes `*.bin`, `*.elf`, `*.zip`, `*.hex`, `local.properties` and `*.bak`.

## Disclaimer

This project is provided as-is, for research and for experimenting with the emulator. It is not affiliated with, endorsed by, or supported by Suunto or Epson. Suunto is a trademark of its owner. This repository does not ship Suunto firmware, memory dumps, proprietary libraries, or signing keys, and the MIT license does not cover any of those.

You are responsible for what you load, on the emulator and especially on a real watch. Writing an image to a real device can brick it, void a warranty, or leave it unusable. Nobody who wrote this emulator, and nobody who hosts this repository, is liable for that, or for any other damage, data loss, or claim that comes out of using it. There is no warranty of merchantability, fitness for a particular purpose, or non-infringement, and there is no promise that the model matches any particular watch, firmware version, or future update.

If you do not accept that, do not use it.

## Layout

| Path | What it is |
| --- | --- |
| `platform/` | Renode platform description and the S1C31W74 peripheral model |
| `fw/` | Synthetic Thumb examples (`happy`, `blink`, `core_demo`, `wdt_reset`, `boot0`). Sources only |
| `web/` | PHP console, JSON API, segment-glass view |
| `scripts/` | Setup, Renode start, snapshot and boot helpers |
| `tests/` | Boot test for the synthetic images |
| `local.properties.example` | Empty template for images you supply yourself |

## License

[MIT](LICENSE). Copyright (c) 2026 core2-emulator contributors.

That license covers this emulator. It does not cover Suunto's firmware, Suunto's trademarks, or Epson's trademarks.
