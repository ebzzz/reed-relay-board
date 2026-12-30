16-channel I2C reed relay and MOSFET controller, Rev E, 2026-12-28
Open relay-controller.kicad_pro in KiCad 7 or later.

Board: 100 x 120 mm, 2 layers, 1.6 mm, 1 oz copper. Min track 0.25 mm, via 0.6/0.3 mm.
Checked in KiCad 7.0.11: ERC 0 errors, 0 warnings. DRC 0 errors, 0 unconnected,
1 cosmetic warning (text over vias on the back).

BEFORE ORDERING
1. Print print-1to1-top.pdf at 100 % (check: board edge = 100 mm). Lay a relay and the
   DB25 on it. Relay row spacing is drawn as 7.62 mm (standard DIL-14).
2. Check the pin 1 mark on the DB25 against the printout.
3. In the PCB editor press B (refill zones), then run DRC once more.

ASSEMBLY
- Relays have 4 pins (2, 6, 8, 14). Holes 1 and 7 stay empty; they are for modern
  DIP reed relays used as spares.
- D1-D10 must be fitted: the relays have no internal diode.
- Address: board 1 all open, board 2 A0 closed, board 3 A1 closed.
- JP4/JP5 open with Raspberry Pi or BeagleBone. JP6 1-2 = 5 V loads, 2-3 = J17.
- Bulk capacitors and fuse are generic sizes: check the footprint against the part you buy.
