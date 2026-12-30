#!/usr/bin/env bash
# Build the JLCPCB production package for the reed relay board.
#
# Output (in production/<name>/, git-ignored):
#   <name>_gerbers.zip     Gerbers + Excellon drill files     -> JLC "Add gerber file"
#   <name>_bom.csv         Comment, Designator, Footprint, LCSC Part #  -> JLC assembly BOM
#   <name>_cpl.csv         Designator, Val, Package, Mid X, Mid Y, Rotation, Layer -> JLC CPL
#   ORDER.txt              order settings to enter by hand (layers, thickness, finish, ...)
#   drc.rpt                DRC report the package was checked against
#   <name>_production.zip  everything above in one file
# <name> = relayctl_rev<REV>_<yyyymmdd>_<git sha>
#
# usage: tools/make_production.sh [--rev A1] [--force] [--allow-dirty]
#   --rev          revision code; default: the PCB title block "Revision"
#   --force        build even if DRC reports errors or unconnected items
#   --allow-dirty  build even with uncommitted changes (the name gets a "-dirty" suffix)
# Set KICAD_CLI to override how kicad-cli is run (default: native, else the KiCad flatpak).
set -euo pipefail

REV=""; FORCE=0; ALLOW_DIRTY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --rev) REV="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --allow-dirty) ALLOW_DIRTY=1; shift ;;
    -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
NAME_BASE="relay-controller"
PCB="$PROJ_DIR/$NAME_BASE.kicad_pcb"
SCH="$PROJ_DIR/$NAME_BASE.kicad_sch"
cd "$PROJ_DIR"
if [ -z "$REV" ]; then
  REV="$(awk 'match($0, /\(rev "[^"]*"/) { print substr($0, RSTART+6, RLENGTH-7); exit }' "$PCB")"
  [ -n "$REV" ] || { echo "No revision: set Revision in the PCB title block (File > Page Settings) or use --rev." >&2; exit 2; }
fi
SILK_REV="$(grep -oE 'rev [A-Z][0-9]+' "$PCB" | head -1 | cut -d' ' -f2 || true)"
if [ -n "$SILK_REV" ] && [ "$SILK_REV" != "$REV" ]; then
  echo "warning: revision $REV, but the silkscreen says rev $SILK_REV" >&2
fi

# --- kicad-cli: native, flatpak, or flatpak from inside a sandbox (e.g. VSCodium flatpak)
if [ -z "${KICAD_CLI:-}" ]; then
  if command -v kicad-cli >/dev/null 2>&1; then KICAD_CLI="kicad-cli"
  elif command -v flatpak >/dev/null 2>&1; then KICAD_CLI="flatpak run --command=kicad-cli org.kicad.kicad"
  elif command -v flatpak-spawn >/dev/null 2>&1; then KICAD_CLI="flatpak-spawn --host flatpak run --command=kicad-cli org.kicad.kicad"
  else echo "kicad-cli not found; set KICAD_CLI" >&2; exit 1; fi
fi
kcli() { $KICAD_CLI "$@" 2>&1 | grep -v -E 'Debug: Adding duplicate image handler' || true; }

# --- refuse while the schematic or PCB editor has the files open, or with uncommitted changes
# (a lock on the .kicad_pro alone is the project manager, which does not write the board)
if ls "$PROJ_DIR"/~*.kicad_pcb.lck "$PROJ_DIR"/~*.kicad_sch.lck >/dev/null 2>&1; then
  echo "The KiCad PCB or schematic editor has the project open (*.lck). Save and close it first." >&2; exit 1
fi
SHA="$(git rev-parse --short HEAD)"
DIRTY=""
if [ -n "$(git status --porcelain --untracked-files=no -- . ':!production' ':!.claude-check')" ]; then
  if [ "$ALLOW_DIRTY" = 1 ]; then DIRTY="-dirty"
  else echo "Uncommitted changes in the project. Commit first, or use --allow-dirty." >&2; git status --short -- . >&2; exit 1; fi
fi

NAME="relayctl_rev${REV}_$(date +%Y%m%d)_${SHA}${DIRTY}"
OUT="$PROJ_DIR/production/$NAME"
rm -rf "$OUT"; mkdir -p "$OUT/gerbers"
echo "== building $NAME"

# --- DRC (zones refilled in memory only; the board file is not changed)
echo "-- DRC"
kcli pcb drc --refill-zones --schematic-parity --severity-error -o "$OUT/drc.rpt" "$PCB" | grep -E 'Found' || true
ERRS="$(grep -A1 -E '^\[' "$OUT/drc.rpt" | grep -c -E '; error$' || true)"
UNCONN="$(sed -n 's/^\*\* Found \([0-9]*\) unconnected.*/\1/p' "$OUT/drc.rpt")"
PARITY="$(sed -n 's/^\*\* Found \([0-9]*\) schematic parity.*/\1/p' "$OUT/drc.rpt")"
if [ "${ERRS:-0}" != 0 ] || [ "${UNCONN:-0}" != 0 ] || [ "${PARITY:-0}" != 0 ]; then
  echo "DRC: $ERRS error(s), ${UNCONN:-?} unconnected, ${PARITY:-?} parity issue(s) (excluded items not counted). See $OUT/drc.rpt" >&2
  grep -A1 -E '^\[' "$OUT/drc.rpt" | grep -B1 -E '; error$' | grep '^\[' | sed 's/(.*//' | sort | uniq -c >&2 || true
  [ "$FORCE" = 1 ] || { echo "Aborting (use --force to build anyway)." >&2; exit 1; }
  echo "  continuing because of --force" >&2
else
  echo "   DRC clean (errors, unconnected and parity: 0)"
fi

# --- Gerbers (JLC: Protel extensions, no X2, no netlist attributes, mask subtracted from silk)
echo "-- Gerbers"
kcli pcb export gerbers -o "$OUT/gerbers/" \
  -l F.Cu,B.Cu,F.Paste,B.Paste,F.Silkscreen,B.Silkscreen,F.Mask,B.Mask,Edge.Cuts \
  --no-x2 --no-netlist --subtract-soldermask --check-zones "$PCB" >/dev/null

# --- Drill (Excellon mm, PTH and NPTH separate, oval holes in "alternate" mode as JLC asks)
echo "-- Drill"
kcli pcb export drill -o "$OUT/gerbers/" --format excellon -u mm --excellon-zeros-format decimal \
  --excellon-oval-format alternate --excellon-separate-th --generate-map --map-format gerberx2 "$PCB" >/dev/null

for want in F_Cu B_Cu F_Mask B_Mask F_Silkscreen B_Silkscreen Edge_Cuts; do
  ls "$OUT/gerbers" | grep -q "$want" || { echo "missing gerber for $want" >&2; exit 1; }
done
ls "$OUT/gerbers"/*.drl >/dev/null || { echo "no drill files" >&2; exit 1; }
echo "   $(ls "$OUT/gerbers" | wc -l) files"

# --- BOM (symbols with "Exclude from BOM" or DNP are left out)
echo "-- BOM"
kcli sch export bom -o "$OUT/bom_raw.csv" \
  --fields 'Value,Reference,Footprint,LCSC,${QUANTITY}' \
  --labels 'Comment,Designator,Footprint,LCSC Part #,Quantity' \
  --group-by 'Value,Footprint,LCSC' --ref-range-delimiter '' --exclude-dnp "$SCH" >/dev/null

# --- CPL (board footprints not excluded from position files and not DNP)
echo "-- CPL"
kcli pcb export pos -o "$OUT/pos_raw.csv" --format csv --units mm --side both --exclude-dnp "$PCB" >/dev/null

python3 - "$OUT" "$NAME" "$PCB" <<'PY'
import csv, re, sys, os
out, name, pcb = sys.argv[1], sys.argv[2], sys.argv[3]
# through-hole footprints (hand-soldered unless JLC THT assembly is ordered)
tht = set()
for m in re.finditer(r'\(property "Reference" "([^"]+)".*?\(attr ([^)]*)\)', open(pcb).read(), re.S):
    if "through_hole" in m.group(2): tht.add(m.group(1))
rows = list(csv.DictReader(open(f"{out}/bom_raw.csv", newline="", encoding="utf-8-sig")))
bom_refs, missing = set(), []
with open(f"{out}/{name}_bom.csv", "w", newline="") as f:
    w = csv.writer(f, quoting=csv.QUOTE_ALL)
    w.writerow(["Comment", "Designator", "Footprint", "LCSC Part #", "Quantity"])
    for r in rows:
        refs = [x.strip() for x in r["Designator"].split(",") if x.strip()]
        bom_refs.update(refs)
        if not r["LCSC Part #"].strip(): missing.append(r["Designator"].replace(",", " "))
        w.writerow([r["Comment"], r["Designator"], r["Footprint"].split(":")[-1], r["LCSC Part #"], r["Quantity"]])
pos = list(csv.DictReader(open(f"{out}/pos_raw.csv", newline="")))
cpl_refs = set()
with open(f"{out}/{name}_cpl.csv", "w", newline="") as f:
    w = csv.writer(f, quoting=csv.QUOTE_ALL)
    w.writerow(["Designator", "Val", "Package", "Mid X", "Mid Y", "Rotation", "Layer"])
    for p in pos:
        if p["Ref"] not in bom_refs: continue
        cpl_refs.add(p["Ref"])
        w.writerow([p["Ref"], p["Val"], p["Package"], p["PosX"] + "mm", p["PosY"] + "mm", p["Rot"],
                    "Top" if p["Side"].lower().startswith("top") else "Bottom"])
os.remove(f"{out}/bom_raw.csv"); os.remove(f"{out}/pos_raw.csv")
smd = sorted(cpl_refs - tht)
sides = {("Top" if p["Side"].lower().startswith("top") else "Bottom") for p in pos if p["Ref"] in smd}
print(f"   BOM: {len(rows)} lines, {len(bom_refs)} parts;  CPL: {len(cpl_refs)} placements "
      f"({len(smd)} SMD on {'/'.join(sorted(sides)) or '-'}, {len(cpl_refs & tht)} through-hole)")
if missing: print("   WARNING: BOM lines without LCSC number:", "; ".join(missing))
nocpl = sorted(bom_refs - cpl_refs)
if nocpl: print("   WARNING: in BOM but not in CPL (excluded from pos files or not on board?):", ", ".join(nocpl))
open(f"{out}/.sides", "w").write("/".join(sorted(sides)))
PY
SMD_SIDES="$(cat "$OUT/.sides")"; rm -f "$OUT/.sides"

# --- order notes
THK="$(awk 'match($0, /\(thickness [0-9.]+/) { print substr($0, RSTART+11, RLENGTH-11); exit }' "$PCB")"
W_H="$(python3 - "$PCB" <<'PY'
import re, sys
xs, ys = [], []
for block in re.split(r'\n\t(?=\()', open(sys.argv[1]).read()):   # top-level items only
    if not re.match(r'\(gr_(line|arc|rect|circle|poly)\b', block) or '(layer "Edge.Cuts")' not in block: continue
    for x, y in re.findall(r'\((?:start|end|mid|xy) ([-\d.]+) ([-\d.]+)\)', block):
        xs.append(float(x)); ys.append(float(y))
print(f"{max(xs)-min(xs):.1f} x {max(ys)-min(ys):.1f}" if xs else "?")
PY
)"
cat > "$OUT/ORDER.txt" <<EOF
Reed relay board RELAY-CTRL-1 rev $REV  ($NAME)
Git commit: $(git rev-parse HEAD)$DIRTY
Built: $(date -Iseconds)

JLCPCB order settings (not read from the files - enter them in the order form):
  Layers ............ 2
  Dimensions ........ $W_H mm (JLC reads it from the Gerbers; check it matches)
  Thickness ......... 1.6 mm   (board file: ${THK:-?} mm)
  Copper ............ 1 oz outer
  Surface finish .... HASL lead-free (ENIG also fine)
  Mask colour ....... any (green is cheapest and fastest)
  Min track/via ..... 0.2 mm / 0.6 mm pad, 0.3 mm drill - standard process, no extra cost
  Board outline ..... routed, rounded corners, 4 x M3 NPTH
  Order number ...... "Remove order number" or "Specify a location"
  Assembly .......... optional. SMD parts are on the ${SMD_SIDES:-?} side; through-hole parts
                      (relays, LEDs, connectors, headers) on top, hand-soldered unless JLC THT
                      assembly is chosen. BOM lines without an LCSC number need one first.
                      Check part rotations in JLC's placement preview before confirming.

Files:
  ${NAME}_gerbers.zip  -> PCB order (Gerbers + drill)
  ${NAME}_bom.csv      -> assembly BOM
  ${NAME}_cpl.csv      -> assembly pick-and-place
  drc.rpt              -> DRC the package was checked against
EOF

# --- zips (drill maps stay in gerbers/ for viewing but are left out of the upload)
( cd "$OUT/gerbers" && zip -q -r "../${NAME}_gerbers.zip" . -x '*drl_map*' )
( cd "$OUT" && zip -q "${NAME}_production.zip" "${NAME}_gerbers.zip" "${NAME}_bom.csv" "${NAME}_cpl.csv" ORDER.txt drc.rpt )

echo "== done: $OUT"
ls -1 "$OUT" | sed 's/^/   /'
