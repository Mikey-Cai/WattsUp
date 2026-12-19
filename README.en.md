# WattsUp

[中文](README.md)

A macOS menu bar app that draws Sankey (flow) diagrams of **where your Mac's power goes** and **what is holding its memory**. Designed for desktop Apple-silicon Macs and developed on a Mac mini (M6) running macOS 27. The interface is in Chinese.

<img src="docs/screenshot.png" width="420" alt="WattsUp panel: memory and power flows">

**Download**: get the zip from [Releases](https://github.com/Mikey-Cai/WattsUp/releases/latest), unzip it and drag WattsUp.app into Applications. The app is not notarized, so macOS blocks the first launch; allow it under System Settings → Privacy & Security → Open Anyway. Requires an Apple-silicon Mac and macOS 14+. The download has no desktop widget.

- **Memory**: five streams (app memory, wired, compressed, file cache, free), counted the same way as Activity Monitor, with a headline "used / total · about N still available". Hover "physical memory", "app memory" or "compressed" to list the ten heaviest processes; you can move the pointer onto the list to read it.
- **Memory headroom**: the badge follows what is left (file cache + free) as a share of physical memory: 20% or more is plenty, 8–20% is tight (the card turns faintly yellow), under 8% is low (red), so it agrees with the numbers beside it. Activity Monitor's memory pressure tracks how busy compression and swapping are and can differ; the system's own level is in the badge tooltip. Swap shows only the amount used, with a note that with plenty of headroom it is mostly pages swapped out earlier.
- **Memory read/write speed**: the combined DRAM bandwidth of all agents, estimated from the memory controller's bandwidth histogram (IOReport · PMP): 4 GB/s buckets, count-weighted midpoints, so bucket rounding alone stays within ±2 GB/s. Two memcpy comparisons on M6 came out +9 % and −2 % (two runs, not a general accuracy figure). The top bucket ends at 128 GB/s and counts as its 126 GB/s midpoint; when more than 5 % of the time falls there the row says the figure may be low. The row is hidden on Macs that do not expose it.
- **Power**: the whole-system reading plus the parts that can actually be read. **Anything unreadable is not shown and never drawn as 0 W**; "other" is the total minus the parts shown.
- **Usage**: all-core CPU busy, split by core type (Super, Performance and Efficiency cores on M6; the split comes from the device tree and is shown only when it matches the kernel's core counts); GPU busy (the driver's "Device Utilization %"); disk read/write speed (all physical disks, mounted disk images excluded); network download and upload speed (Ethernet and Wi-Fi combined, VPN/proxy tunnels excluded so traffic is not counted twice). Unavailable rows are hidden. The usage card and menu bar grid share a sampler.
- **ANE activity** shows the share of time each Neural Engine spends outside idle and the average across both engines. Background work and activity just after inference count too.
- **Menu bar readout** defaults to a two-row grid with CPU and GPU busy on the left and available memory and system power on the right. The memory bar shows the share in use. The power bar fills at a configurable ceiling of 80 W by default. Single-line mode shows power and available memory. Icon-only mode hides all readings.
  - Under 设置 → 菜单栏, choose 两行六格 for a third column at the same font size or 三行六格 for three smaller rows in two columns. Both add average ANE activity and network speed by default. Each grid remembers its own layout. Choosing a metric already in another cell swaps the two.
  - Disk reads and writes share one cell, as do downloads (↓) and uploads (↑). K, M and G stand for KB/s, MB/s and GB/s. Hover for full units.
- **Panel**: hangs under the menu bar icon and can be resized; pin it to keep it in place, on top, anywhere on screen. Drag any card to reorder them, and choose in the settings which cards to show (at least one). Theme color, flow direction (total on the left or right) and refresh interval are adjustable; a 玻璃 (glass) slider goes from clear to tinted, like the Liquid Glass setting on iPhone, changing only the glass while text and charts stay fully opaque (system Liquid Glass on macOS 26 and later).
- **Desktop widget** (needs your own signing, see below): small shows total power and memory; medium adds CPU, GPU and swap.
- System frameworks only. **No network access**, no data collection.

## Where the power numbers come from

Measured on M6 + macOS 27:

| Part | Source | Notes |
|---|---|---|
| Total | AppleSMC `PSTR` (system power sensor) | Not checked against a wall-plug meter |
| GPU | IOReport "GPU Energy" energy delta ÷ time | Cross-checked against `powermetrics`; same magnitude |
| CPU (estimate) | AppleSMC `PP0b` | Follows CPU load (about 2.5 W idle, about +10 W at full load) and does not rise under a GPU-only load, so it does not double count with GPU. Apple does not document which circuits it covers, hence "estimate". CPU busy % is shown under it |
| Other | Total − the parts above | Memory, storage, interface chips, power conversion losses and measurement error |

On this M6, `powermetrics` provides no separate ANE or DRAM power readings. Their power stays in “Other”.

ANE activity comes from IOReport’s `SoC Stats / PMGR Counters`. For each engine, WattsUp divides the change in `ANE0_SYS_IDLE` or `ANE1_SYS_IDLE` by the change in the sample timestamp and subtracts that fraction from one. Clock counters provide a sanity check. This system-wide metric measures active time and cannot tell how much compute capacity was used. Missing channels, the first sample and invalid counters hide the row. Idle reads 0%.

Sensors have three failure states: never read on this Mac (hidden), read before but failed this time ("读取失败", read failed), or frozen at the same value for a while ("数据未更新", not updating; kept out of the diagram). If the parts ever add up to more than the total in one frame, the less reliable CPU estimate is dropped first; readings are never rescaled into a split that merely looks right.

The memory accounting is derived in [docs/memory-methodology.md](docs/memory-methodology.md) (Chinese).

## Build

Requires macOS 14+ and Xcode (command line tools). No third-party dependencies.

```sh
git clone https://github.com/Mikey-Cai/WattsUp.git
cd WattsUp
./scripts/test.sh
./scripts/build.sh
open build/WattsUp.app
```

With nothing configured, the app is signed ad hoc and built **without the desktop widget**; everything else works.

### Getting the desktop widget

The widget shares data with the app through an App Group, which needs your own Team ID. Set these two variables in the environment or in a new `scripts/local.env` (ignored by git):

```sh
WATTSUP_SIGN_IDENTITY="Apple Development: you@example.com (XXXXXXXXXX)"   # or the certificate's SHA-1
WATTSUP_TEAM_ID=ABCDE12345                                               # the certificate's OU
```

`security find-identity -v -p codesigning` lists your certificates. Then run `./scripts/build.sh` again; the App Group is `<Team ID>.io.github.mikey-cai.wattsup`.

Copy `WattsUp.app` into /Applications and open it once, then right-click the desktop → Edit Widgets and search for WattsUp. From other folders the system may not list it in the widget gallery.

Signing deliberately omits the hardened runtime (`-o runtime`). The main app is not sandboxed (reading AppleSMC and IOReport requires that) and only declares the App Group; the widget extension is sandboxed as WidgetKit requires and only reads a small JSON file in the shared container.

## Command line

```sh
WattsUp.app/Contents/MacOS/WattsUp --dump-json         # sample once and print every reading (missing field = unknown, not 0)
WattsUp.app/Contents/MacOS/WattsUp --probe             # read-only enumeration of all SMC keys
WattsUp.app/Contents/MacOS/WattsUp --processes         # top 10 processes by memory / compressed memory
WattsUp.app/Contents/MacOS/WattsUp --measure-overhead  # CPU time spent by sampling itself
WattsUp.app/Contents/MacOS/WattsUp --widget-snapshot   # write the widget data once
WattsUp.app/Contents/MacOS/WattsUp --cross-check-gpu   # compare GPU with powermetrics (needs the optional helper below)
python3 scripts/calibrate2.py                          # staged calibration: idle, CPU, GPU, memory bandwidth, disk
```

`helper/` contains an **optional** root helper that runs `powermetrics` once when WattsUp asks, to cross-check the GPU reading. The app does not need it day to day. Install with `sudo zsh helper/install.sh`; remove with `sudo zsh helper/install.sh --uninstall`.

## Layout

```text
Sources/WattsUpCore       Pure logic: memory accounting, Sankey layout, power split, sensor state, usage math, card order and visibility, panel geometry, widget snapshot
Sources/CSensors          C interfaces to AppleSMC / IOReport (energy counters, ANE idle counters and state histograms)
Sources/WattsUpHardware   Sampling: power, memory, memory bandwidth, CPU busy %, usage (per-core-type CPU, GPU, ANE, disk, network), per-process memory
Sources/WattsUp           Menu bar panel, SwiftUI views, hover process list, sampling schedule
Sources/WattsUpWidget     WidgetKit desktop widget (packed into an .appex by build.sh)
Tests/WattsUpCoreTests    Unit tests
```

## Caveat

AppleSMC and IOReport are not stable public interfaces; a system update can remove a reading or change what it means. WattsUp's rule is to say when it cannot read something rather than guess.

MIT licensed; see [LICENSE](LICENSE) and [THIRD_PARTY.md](THIRD_PARTY.md).
