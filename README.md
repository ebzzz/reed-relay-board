# Reed relay board (RELAY-CTRL-1)

16-channel I²C controller for reed relays and MOSFET outputs, rev **A1**. One MCP23017 drives:

| Channels | What | Where |
|---|---|---|
| CH1–CH10 | Reed relays K1–K10 (RGT 13), one floating contact pair each | DB25 J1 |
| CH11–CH14 | Logic outputs for an external 4-channel relay module (active low, 5 V) | J18 |
| CH15–CH16 | Low-side MOSFET outputs with flyback diode | J15, J16 |

Up to 8 boards can share one I²C bus (address jumpers). Boards 0–7 are identical; only the address jumpers differ.

Open `relay-controller.kicad_pro` in **KiCad 10**. The files are saved in KiCad 10 format and won't open in KiCad 7.

## Documentation

All generated from the KiCad files by `tools/make_docs.sh`. Run it again after every change.

| File | Contents |
|---|---|
| [docs/schematic.pdf](docs/schematic.pdf) | Schematic, 4 sheets: power and I²C, relay drivers CH1–CH10, CH11–CH16, reed contacts and DB25 |
| [docs/bom.csv](docs/bom.csv) | BOM per board, fitted parts first, then DNP options |
| [docs/print-1to1-top.pdf](docs/print-1to1-top.pdf) | Top side at 1:1 on A4, with real drill sizes, for checking parts against the footprints |
| [docs/check.txt](docs/check.txt) | ERC and DRC summary for the files the docs were made from |

## Board

- 81 × 110 mm, 2 layers, 1.6 mm, four M3 mounting holes on a 73 × 102 mm grid
- Through-hole parts (relays, LEDs, connectors) on top. All SMD parts on the bottom.
- Net classes: Default 0.25 mm, POWER 1.0 mm (+5V, +VLOAD, VEXT, OUT15/16), CONTACT 0.4 mm (reed contacts)
- Load paths are routed at 1.0 mm: +5V from J1-25 to JP6, VEXT, JP6 → F1 → +VLOAD. The relay and logic branches of +5V are 0.4 mm (≈110 mA in total).
- Custom rule: reed contact nets keep 0.5 mm from all control-side copper
- Min track 0.2 mm, via 0.6/0.3 mm

## Connectors

### J1: DB25 female (Assmann A-DF 25 A/KG-T1)

Relay *n* uses pins *n* and *n*+13, so each pair sits side by side in the connector and in a ribbon cable.

| Pin | Signal | Pin | Signal |
|---|---|---|---|
| 1–10 | RC1_A … RC10_A | 14–23 | RC1_B … RC10_B |
| 11 | GND | 24 | GND |
| 12 | SCL | 25 | +5 V in |
| 13 | SDA | shell | GND |

The board is powered over the DB25: +5 V on pin 25, GND on pins 11, 24 and the shell. The input must stay below 6 V. Consumption is 92 mA nominal and 108 mA worst case, not counting CH11–CH16 loads.

### J18: external 4-channel relay module

| Pin | 1 | 2 | 3 | 4 | 5 | 6 |
|---|---|---|---|---|---|---|
| Signal | GND | IN1 / CH11 | IN2 / CH12 | IN3 / CH13 | IN4 / CH14 | +5 V |

Made for the generic "4-channel relay module for Raspberry Pi" (eBay/AliExpress, SRD-05VDC relays, optocoupler inputs, active low). The pin order matches its header, so a straight 6-wire cable works. Check your module's header order against the table first.

The IN pins are wired directly to the MCP23017 GPIOs, at 3.3 V logic with no buffer. That works because each IN pin drives an indicator LED and an optocoupler LED in series from 5 V: 3.3 V is too little to light them, so the relay stays off.

- **GPIO low = relay on.** GPIO high, or the pin left as an input, means relay off.
- Write OLATB = 0x3C before setting IODIRB, so CH11–CH14 start off (see Firmware notes).
- The module's +5 V comes from DB25 pin 25: about 70 mA per energised relay, so up to 280 mA. If the module has a JD-VCC jumper, leave it fitted.

### J15, J16: low-side outputs CH15, CH16

| Pin | 1 | 2 | 3 |
|---|---|---|---|
| Signal | OUT (MOSFET drain) | +VLOAD | GND |

Q15/Q16 are AO3400A, with SS14 flyback diodes to +VLOAD. +VLOAD goes through F1 (1.1 A polyfuse) and is chosen with JP6:

| JP6 | Load supply |
|---|---|
| 1–2 | the board's +5 V (from the DB25) |
| 2–3 | J17, 5–24 V DC (terminal block, pin 1 = +, pin 2 = GND) |
| open | none; the loads have their own supply |

J17 has no reverse-polarity protection.

### J2–J5: power headers

| Header | Pins | Use |
|---|---|---|
| J5 | +5 V, GND | alternative 5 V input next to the DB25 |
| J3 | +5 V, +5 V | 5 V for test or extra loads |
| J4 | +3V3, +3V3 | 3.3 V for test (from U2, AP2112K, 600 mA max) |
| J2 | GND, GND, GND | ground for probes |

## I²C address

MCP23017 address `0100 A2 A1 A0`. Solder jumpers JP1 (A0), JP2 (A1) and JP3 (A2) are open = 0, closed = 1, with 10 k pull-downs.

Board *n* has address 0x20 + *n*: close the jumpers for the bits of *n*.

| Board | Jumpers closed | Address |
|---|---|---|
| 0 | none | 0x20 |
| 1 | JP1 | 0x21 |
| 2 | JP2 | 0x22 |
| 3 | JP1 + JP2 | 0x23 |
| 4 | JP3 | 0x24 |
| 5 | JP1 + JP3 | 0x25 |
| 6 | JP2 + JP3 | 0x26 |
| 7 | JP1 + JP2 + JP3 | 0x27 |

The I²C pull-ups R5/R6 (4.7 k to 3.3 V) aren't fitted. The host provides them (Raspberry Pi, BeagleBone). Fit them only if the host has none, and only on one board per bus.

## Firmware notes

- At power-on all GPIOs are inputs. R201–R216 hold every MOSFET off, and the J18 module stays off through its own pull-ups.
- Startup order: write OLATA/OLATB first, then IODIRA/IODIRB = 0x00. Leave GPPUA/GPPUB = 0x00, because the internal pull-ups can partly turn the MOSFETs on.
- OLAT for CH11–CH14 (GPB2–GPB5) must be **1** before those pins become outputs. Otherwise the active-low J18 module switches on at startup. Safe start value: OLATA = 0x00, OLATB = 0x3C.
- GPA7 and GPB7 (CH8, CH16) are used as outputs only, as the current MCP23017 datasheet requires.
- Each channel's LED is on when the GPIO is high, i.e. relay or output on (1 k, about 1.4 mA, red LEDs).
- Wait 2 ms after switching a reed relay before relying on the contact.

## Reed relays

- RGT 13/1-03/505/01. Measured 2026-12-28: coil on pins 2 and 6, about 700 Ω (7.1 mA at 5 V); contact on pins 8 and 14.
- No internal diode, so **D1–D10 must be fitted**.
- 3D model: `relayctl.3dshapes/Relay_RGT13_DIL14.step`, generated by `tools/make_relay_3d.py` (7 × 20 mm body, 0.5 mm standoff, 5.0 mm body height, so the top is 5.5 mm above the board, as measured).
- The footprint has holes for pins 1 and 7 too, so modern DIP-14 reed relays can be fitted as spares. On the RGT 13 those holes stay empty.
- Contact rating: max 100 V, 0.5 A, about 10 VA. Intended for 0–5 V signals up to 1 MHz. Don't switch battery + through a reed contact.
- The contacts float and are isolated from the control side for functional reasons only. This is not a safety barrier.

## Assembly

- BOM: [docs/bom.csv](docs/bom.csv). Every SMD part (all on the bottom) has an LCSC number, so JLC can assemble them. Through-hole parts (relays, LEDs, DB25, headers, terminal block) have none and are hand-soldered.
- C5 (47 µF 35 V, C2836440) is a 6.3 × 5.4 mm can on the 6.3 × 7.7 mm footprint. The pads differ by 0.1 mm, so it fits.
- **LEDs**: LED1–LED10, LED15 and LED16 are 5 × 2 mm rectangular through-hole LEDs. LED21–LED36 are PLCC-2 SMD footprints for the same LEDs, an alternative to the through-hole ones. They are marked DNP. Fit one or the other per channel, never both.
- The bulk capacitors (C1, C5) and the fuse (F1) are generic sizes. Check the footprint against the part you buy.
- Pin header shunts: one for JP6.
- 3D models: standard KiCad models for all fitted parts. F1 uses `C_1812_4532Metric` (KiCad 10 has no 1812 fuse model). LED21–36 (DNP PLCC-2 alternates) have no model, because KiCad has none for that footprint. If SMD parts don't show in the 3D viewer, turn on "Show SMD" in its left toolbar.

## Before ordering

1. Print `docs/print-1to1-top.pdf` at 100 %. The board outline must measure 81 × 110 mm. Lay a relay, the DB25 and a 5 × 2 mm LED on it.
2. Check the DB25 pin 1 mark against the printout.
3. In the PCB editor press **B** (refill zones), save, then run DRC. It must report 0 unconnected items.
4. Run `tools/make_docs.sh` and check `docs/check.txt`.
5. Commit, then run `tools/make_production.sh` (see below).

## Production package (JLCPCB)

```sh
tools/make_production.sh               # revision from the PCB title block
tools/make_production.sh --rev A2      # override the revision
tools/make_production.sh --force       # build despite DRC errors (still writes drc.rpt)
tools/make_production.sh --allow-dirty # build with uncommitted changes (name gets "-dirty")
```

It refuses to build if DRC finds errors, unconnected items or schematic/PCB mismatches, if there are uncommitted changes, or if the PCB or schematic editor has the files open. Output goes to `production/relayctl_rev<REV>_<date>_<sha>/` (git-ignored):

- `*_gerbers.zip`: Gerbers (Protel extensions, no X2, mask subtracted from silk) and Excellon drill files (mm, PTH and NPTH separate). Upload this for the PCB.
- `*_bom.csv` / `*_cpl.csv`: JLC assembly BOM (DNP left out) and pick-and-place. The script lists BOM lines that still lack an LCSC number.
- `ORDER.txt`: settings to enter by hand: 2 layers, 1.6 mm, 1 oz, HASL lead-free.
- `drc.rpt`: the DRC the package was checked against.
- `*_production.zip`: all of the above in one file.

Set `KICAD_CLI` to override how kicad-cli is run (default: native, else the KiCad flatpak).

## License

Copyright Erik Bengtsson 2026.

This source describes Open Hardware and is licensed under the CERN-OHL-P v2 (permissive), see [LICENSE](LICENSE). It covers the KiCad design files, the 3D model, the docs and the scripts.

You may redistribute and modify this source and make products using it under the terms of the CERN-OHL-P v2 (https://ohwr.org/cern_ohl_p_v2.txt). This source is distributed WITHOUT ANY EXPRESS OR IMPLIED WARRANTY, INCLUDING OF MERCHANTABILITY, SATISFACTORY QUALITY AND FITNESS FOR A PARTICULAR PURPOSE. Please see the CERN-OHL-P v2 for applicable conditions.
