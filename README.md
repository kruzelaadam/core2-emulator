# Core 2 emulator

![Browser console: Core 2 segment glass beside the raw LCD matrix](docs/console.png)

Local [Renode](https://renode.io/) model of the Epson S1C31W74 (die mark C31W74201) used in the Suunto Core 2, plus a browser console that draws the segment LCD and the five case buttons. The CPU is a Cortex-M0+. You run it on your own machine. Nothing in this repository phones home, and the console answers only on localhost.

The model is built from the chip manual's memory map and from watching what firmware actually touches: clocks, the watchdog, GPIO, the LCD32B controller, a handful of T16 timers, I2C, the RTC interrupt flags, and the display RAM. It is not a transistor-level copy of the die, and it is not a Suunto product.

Synthetic firmware in `fw/` is included as source and is what the boot test runs. A real watch image is not in this repository. If you already have your own images, the console can load them into the emulated flash. This project does not download firmware and does not ship any.

## The four projects

| Project | What it is for |
| --- | --- |
| **[core2-hardware](https://github.com/kruzelaadam/core2-hardware)** | **the watch itself**: everything known about the hardware: processor, display, sensors and their ranges, battery, memory, the Bluetooth chip and how the chips talk to each other, both bootloaders |
| **core2-emulator** (this repository) | runs a firmware image on a computer, to look at it and test it before a real watch gets it |
| **[core2-corium](https://github.com/kruzelaadam/core2-corium)** | Corium, an alternative firmware for the Suunto Core 2: sources and build scripts |
| **[core2-ota-flasher](https://github.com/kruzelaadam/core2-ota-flasher)** | Suunto Core 2 Flasher II, the Android app that sends an image to the watch over Bluetooth |

**Getting Corium into a watch:**

1. Build the Corium `.bin` from your own copy of the official firmware with [core2-corium](https://github.com/kruzelaadam/core2-corium).
2. Optional: try it here. Upload `Bootloader1`, `Bootloader2` and the new Application together in the [browser console](#browser-console) and choose "boot App".
3. Send it to the watch with [core2-ota-flasher](https://github.com/kruzelaadam/core2-ota-flasher). The emulator itself cannot flash a watch.

The complete guide, with the way back to the official firmware, is [INSTALL.md in core2-corium](https://github.com/kruzelaadam/core2-corium/blob/main/docs/INSTALL.md).

None of the four repositories contains Suunto firmware. Use your own watch and your own copy, and do not share the official firmware or a built image, because a built image contains Suunto's code too. Flashing is at your own risk.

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

## Hardware

The watch is two chips, a custom segment glass, five buttons, and a few parts on I2C. This emulator runs the Epson. The Bluetooth chip is not in the model at all.

### Epson S1C31W74

Die mark C31W74201. The main microcontroller. Renode supplies the core (`CPU.CortexM`, `cortex-m0+`) and the NVIC. One Python peripheral at `0x40000000` (12 KiB) is every Epson register the model implements. Byte, half-word and word accesses all land on the same 16-bit registers.

The clock generator is modelled, and it retunes the CPU.

- Internal oscillator: 1, 2, 8, 12, 16 or 20 MHz. Frequency codes 2 and 3 stay at 8 MHz. Code 7 is the 20 MHz run clock. This die does not go past 20 MHz, so oscillator-3 codes 6 and 7 stay there too.
- 32.768 kHz oscillator, and oscillator 3 up to 20 MHz.
- `CLGSCLK` picks the source and the divider. That frequency is written to `PerformanceInMips` (integer, clamped to 1..20) and to the SysTick clock. At 32 kHz the core still runs at 1 MIPS, about 30 times too much code per virtual second. Renode has no fractional MIPS.
- System-protection key `0x0096` in `SYSPROT`. Writes to the regulator select, the clock-source registers and the watchdog are ignored until that key is stored.
- The oscillator-stable flag is an edge, not a level. Reset already has the internal oscillator enabled and the flag clear. A 0-to-1 on the enable bit sets it. Auto-trim (`IOSCSTM`) completes in the same write: the bit clears and the trim-end flag is raised. Silicon waits for the 32 kHz oscillator. The model does not.

Memory, as Renode mapped memories, matching figure 4.1.1 of the chip manual rev 1.1:

| Region | Address | Size | In this emulator |
| --- | --- | --- | --- |
| Flash | `0x00000000` | 512 KiB | Plain RAM. Your image is loaded into it. Nothing programs it, and there is no wait-state or lock controller beyond a stored `FLASHC` register. |
| QSPI XIP | `0x00080000` | 1 MiB | Plain RAM. The QSPI block itself is not modelled. |
| SRAM | `0x20000000` | 128 KiB | Plain RAM. A watchdog reset does not clear it. |
| Display RAM | `0x20200000` | 1 KiB | The two LCD frame buffers. The console reads it every snapshot. |
| USB RAM | `0x20400000` | 1 KiB | Plain RAM. There is no USB device. |

### Watchdog

WDT2. It is the NMI, not one of the IRQ lines. The counter clock follows the manual: internal oscillator or oscillator 3 divided by 8192..65536, or 32.768 kHz divided by 128..1024, and the divider is only counted when that oscillator is enabled. Compare is 10 bits. A kick restarts the count. Expiry either pend the NMI (exception 2, not IRQ 2) or reset the CPU, the NVIC and this peripheral. SRAM, flash and display RAM stay. The reset test depends on that. The timer is a Renode `LimitTimer` on the machine clock.

### GPIO

Nine ports, `P0` at `0x40000200`, each port 16 bytes: data, direction, resistor control, interrupt flags, interrupt control, chatter, mode, function select. Port interrupts share IRQ 2. Input-enabled bits read the pin. Output-enabled bits read the latch. Falling or rising edges set the interrupt flag when that edge is armed.

The five case buttons are port 2, active low, with pull-ups. Nothing else on the ports is wired to a physical part. `P0.2` is the pin the firmware pulse-width modulates from a timer. The model will show that pin if firmware writes it. It does not attach a backlight, a vibrator, or a beeper to it.

`0x40002FF0` is not a silicon register. A 16-bit write of `(port << 8) | levels` forces the input pins. The console uses it for the buttons.

### Segment LCD

The controller is the LCD32B at `0x40000800`. The glass is 72 segments by 32 commons, scanned at 1/32 duty, double buffered. Display RAM is two areas of 512 bytes. Area `n` is `0x20200000 + 0x200 * n`. One 32-bit word per segment, bit `n` is common `n`, with the segment and common reversal the firmware programs.

Modelled registers, with the writable-bit masks from chapter 20.8 of the manual: clock, control, both timing registers, power, display control (`DSPAR`, reversal, display on), the two common-enable registers, the interrupt flag. Turning the module enable off clears the display-on bits. The controller does not compute pixels in Python. The browser does. `web/core_glass.js` takes the same register fields the silicon uses to decide which RAM bit is on the glass (`LDUTY`, `DSPAR`, `SEGREV`, `COMREV`, `DSPC`, `DSPREV`, `COMxDEN`) and paints them.

What that paint is:

- Three dot-matrix bands, 49 wide: 7 rows, 14 rows, 7 rows. Pixel `(x, y)` in a band is one segment and one common. The firmware's own layout table puts them at commons 2..8, 9..22 and 24..30, segments 1..49.
- The mode underline, the same 49 dots on common 23. Alti, baro, compass, dive and the tool mark are slices of that row.
- A 120-tick ring inside the bezel, one segment each, clockwise from just after 12 o'clock. The firmware uses it for the compass bearing and the seconds tick.
- Icons whose pins are known: full battery (segments 10..12, common 1), Bluetooth (42, 1), the up and next hints (50, 4 and 50, 18), the back arrow (46, 23).
- Icons whose pins are not known sit on segment 200, outside the scan, so a stray bit cannot light them. The empty-battery shell, the barometer trend marks, the snorkel waves, lock, alarm and the down hint are in that set.

The words ALTI, BARO, COMP, DIVE, the vertical divider and the SUUNTO wordmark are drawn by the page. They are print on the glass, not segments, so no RAM bit can turn them off.

### Timers

Four T16 channels, because the firmware busy-waits on the preset bit of each of them. Bases and IRQ lines come from the firmware's own vector table:

| Base | IRQ | What the firmware uses it for |
| --- | --- | --- |
| `0x40000160` | 5 | A channel whose handler clears `0x4000016A` |
| `0x400003A0` | 7 | The channel the first bootloader's handler clears at `0x400003AA` |
| `0x40000480` | 18 | Beep. The application handler treats the underflow as the end of the beep, and also clears `0x4000048A`. |
| `0x40000680` | 13 | Software PWM on `P0.2`. The handler clears `0x4000068A`. |

Each channel has clock, one-shot mode, run, reload, count, and a single underflow interrupt. The count register crawls while you read it, so a busy-wait can finish. There is no speaker and no lamp. The beep channel raises an IRQ. It does not make a sound. The Epson sound peripheral (its own IRQ) is not modelled either.

### I2C

Two masters, `i2c0` at `0x400003C0` and `i2c1` at `0x400006C0`. Start, stop, address and data are faked inside the write to the control and transmit registers. Every 7-bit address ACKs, so a probe loop cannot hang. An address the model does not know is a 256-byte RAM: a write sets the pointer, further writes store, reads return the last byte.

Three parts are real devices on the board, and only those have fixed contents.

**24xx512 EEPROM**, 64 KiB, on `i2c0` address `0x50`. 16-bit address, 128-byte page writes that wrap inside the page, erased to `0xFF`. The firmware stores its settings as a record plus a checksum, and `0xFF` means "use the default". An all-zero EEPROM would load zeroed settings, so the model must not come up that way. The console points the part at `%LOCALAPPDATA%\s1c31-tools\runtime\eeprom.bin` and writes it back when the image writes it. The file is read when the machine is created. Delete it, or use the wipe control, and the next boot is blank again. With no file configured, the EEPROM lives only in the Renode process.

**LPS27HHW** barometer, addresses `0x5C` and `0x5D`. `WHO_AM_I` is `0xB3`, which is the id the firmware accepts as this part. Pressure is fixed at 1013.25 hPa, stored the way the part stores it (`hPa * 4096`, little-endian at `0x28`). Temperature is fixed at 25.00 °C (`°C * 100` at `0x2B`). The data-ready bits are always set, including when the output data rate is zero, because the firmware only tests the bit. Software reset completes immediately. A stuck reset bit is, on the real part, a one-second timeout and then a dead altimeter. The numbers never change, so altitude, a barometer trend and a temperature reading do not move.

**BMM350** magnetometer, addresses `0x14` and `0x15`. `CHIP_ID` at register 0 is `0x33`. No sample registers are filled in. A compass heading from this model is whatever the firmware does with a chip id and zeros.

### Real-time clock

RTCA at `0x400000C0`. Only the interrupt side exists. The firmware never reads the calendar counters. It keeps its own clock off the 1-second flag.

A 128 Hz tick, while the RTC run bit is set, raises the 1/32 s, 1/8 s, 1/4 s, 1/2 s and 1 s flags, and from the 1 s flag the minute, hour and day flags. A second timer at 100 Hz runs the stopwatch flags (100 Hz, 10 Hz, 1 Hz) while the stopwatch run bit is set. IRQ 4 is level-high when an enabled flag is set. Flags are write-1-to-clear. The 32.768 kHz crystal is not simulated as a clock source for this. The ticks come from Renode `LimitTimer`s on the machine clock, so they follow virtual time, including the console's real-time pace.

### On the Epson die, and not modelled

The platform comment names these blocks, and none of them has behaviour here. A read of an unimplemented register returns 0 and logs once. A write is stored and reads back. Firmware that actually needs the block will spin.

- DMA.
- Both supply detectors. Nothing measures the battery. The battery icon is just segments.
- UART and the SPI master.
- QSPI. The 1 MiB window at `0x00080000` is RAM, not a serial flash.
- The IR remote receiver.
- USB. The 1 KiB buffer at `0x20400000` is RAM, not a device controller.
- The on-chip sound generator. The beep timer still runs and raises its IRQ. It does not produce samples.
- The on-chip RF converter. Bluetooth is the other chip, below, and that is not modelled either.

Any T16 channel other than the four in the table above is the same: not there. The firmware's preset wait is why those four exist and the rest do not.

### Nordic nRF54L10

Bluetooth is not the Epson. It is a separate Nordic nRF54L10, with its own flash and its own signed image. The Epson talks to it. This emulator does not boot that chip, does not model the link, and does not speak BLE. The Bluetooth segment on the glass lights when the Epson firmware sets that bit. Nothing is paired, and nothing is advertising.

### Buttons, as the case is built

| Button | Where | Key | Port bit |
| --- | --- | --- | --- |
| Up | upper right | ↑ | P2.0 |
| Next | right | Enter or → | P2.1 |
| Down | lower right | ↓ | P2.2 |
| Lock | lower left | L | P2.3 |
| Back | left | Backspace or ← | P2.4 |

Next and back were checked against the setup wizard. Up and down are P2.0 and P2.2. The button-lock filter in the firmware only lets P2.3 and P2.4 through, and the lock key is P2.3. The console holds the mask down while the pointer or the key is down, and releases it on the way up.

## How the model is put together

Renode owns the CPU, the NVIC and the mapped memories. One Python peripheral, `platform/s1c31w74.py`, is the register window. What each block does is in the hardware section above.

The file in git is not what Renode loads. `platform/s1c31w74.repl` contains a placeholder filename, because Renode resolves that path from its own process directory (for `renode-test`, that is the Renode install, not the repository) and a checkout path is not always ASCII. `scripts/setup.ps1` and the PHP console copy the script to `%LOCALAPPDATA%\s1c31-tools\runtime\` and write a platform file there with an absolute path. `scripts/run.resc` and `tests/boot.robot` load that generated file. The copy under AppData is disposable. Edit `platform/s1c31w74.py` in the repository, then run the console or `setup.ps1` again so the copy is refreshed.

## The glass

`web/core_glass.js` reads a snapshot of display RAM and of the LCD32B registers.

The matrix on the right is the RAM as the controller scans it. The watch on the left is that pin state, drawn on a Core 2 outline. Dot bands are the firmware's own layout: 49×7, 49×14 and 49×7, plus the single-pixel mode underline. The ring is 120 segments, walked clockwise from just after 12 o'clock, one segment per tick. Hover a segment or a cell to see the SEG and COM. Click a segment, then a cell, to override a mapping; the override stays in this browser's local storage. A cell click with nothing selected flips that RAM bit, which is a poke into the running machine.

## Buttons

The five keys are the case buttons in the hardware section. The console posts the mask to `api.php?action=buttons`, and the model drives P2 through `0x40002FF0`.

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

## Strict memory check

Renode lets through three things that stop a real Cortex-M0+ with a HardFault or damage the image: unaligned access, access outside the memory map, and writes to flash. `scripts/strict_memory.cs` is a Renode monitor extension that reports them. After the platform is loaded, send these two lines to the monitor, for example from the Monitor box of the console. `include` needs an absolute path when Renode was not started from the repository root:

```
include @scripts/strict_memory.cs
sysbus.cpu StrictMem "C:/temp/strict.txt"
```

The file first gets the line `alive`, which shows that the check is running (after 1000 memory accesses). After that there is one line for every offending place in the code: `UNALIGNED`, `NOMEM` or `FLASHWRITE`, with the program counter, the address, the width and the link register. An image without a problem leaves only `alive`. Emulation is several times slower with the check on.

Two more differences from the watch to remember when you test:

- RAM is zero when the emulator starts. On the watch it holds whatever was there before, also after flashing. Fill `0x20000000` to `0x2001FFFF` with random bytes and reset the CPU to see what your image does then.
- At 32 kHz the core runs about 30 times more code than the chip would. A long calculation that trips the watchdog on the watch can pass here.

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
| `scripts/` | Setup, Renode start, snapshot and boot helpers, strict memory check |
| `tests/` | Boot test for the synthetic images |
| `local.properties.example` | Empty template for images you supply yourself |

## License

[MIT](LICENSE). Copyright (c) 2026 core2-emulator contributors.

That license covers this emulator. It does not cover Suunto's firmware, Suunto's trademarks, or Epson's trademarks.
