#!/usr/bin/env bash
# Regenerate the documentation of the reed relay board from the KiCad files.
#
# Output (in docs/):
#   schematic.pdf        all schematic sheets
#   bom.csv              per-board BOM, grouped (fitted parts first, then DNP options)
#   print-1to1-top.pdf   top side at 1:1 on A4 (copper, silkscreen, fab, real drill sizes)
#                        print at 100 % and lay the relays / DB25 on it
#   check.txt            ERC and DRC summary the docs were generated from
#
# usage: tools/make_docs.sh
# Set KICAD_CLI to override how kicad-cli is run (default: native, else the KiCad flatpak).
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
NAME="relay-controller"
SCH="$PROJ_DIR/$NAME.kicad_sch"
PCB="$PROJ_DIR/$NAME.kicad_pcb"
OUT="$PROJ_DIR/docs"
cd "$PROJ_DIR"

if [ -z "${KICAD_CLI:-}" ]; then
  if command -v kicad-cli >/dev/null 2>&1; then KICAD_CLI="kicad-cli"
  elif command -v flatpak >/dev/null 2>&1; then KICAD_CLI="flatpak run --command=kicad-cli org.kicad.kicad"
  elif command -v flatpak-spawn >/dev/null 2>&1; then KICAD_CLI="flatpak-spawn --host flatpak run --command=kicad-cli org.kicad.kicad"
  else echo "kicad-cli not found; set KICAD_CLI" >&2; exit 1; fi
fi
kcli() { $KICAD_CLI "$@" 2>&1 | grep -v -E 'Debug: Adding duplicate image handler' || true; }

mkdir -p "$OUT"
TMP="$PROJ_DIR/.claude-check/docs-tmp"; rm -rf "$TMP"; mkdir -p "$TMP"

echo "-- schematic.pdf"
kcli sch export pdf -o "$OUT/schematic.pdf" "$SCH" >/dev/null

echo "-- print-1to1-top.pdf"
kcli pcb export pdf --mode-single -o "$OUT/print-1to1-top.pdf" \
  -l F.Cu,F.Silkscreen,F.Fab,Edge.Cuts --scale 1 --ibt --drill-shape-opt 2 \
  --black-and-white --check-zones "$PCB" >/dev/null

echo "-- bom.csv"
kcli sch export bom -o "$TMP/bom_raw.csv" \
  --fields 'Reference,${QUANTITY},Value,Footprint,LCSC,${DNP}' \
  --labels 'Designator,Qty,Value,Footprint,LCSC,DNP' \
  --group-by 'Value,Footprint,LCSC,${DNP}' --ref-range-delimiter '' "$SCH" >/dev/null
python3 - "$TMP/bom_raw.csv" "$OUT/bom.csv" <<'PY'
import csv, re, sys
rows = list(csv.DictReader(open(sys.argv[1], newline="", encoding="utf-8-sig")))
def key(r):
    first = r["Designator"].split(",")[0].strip()
    m = re.match(r"([A-Za-z]+)(\d+)", first)
    return (bool(r["DNP"].strip()), m.group(1) if m else first, int(m.group(2)) if m else 0)
rows.sort(key=key)
with open(sys.argv[2], "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["Designator", "Qty per board", "Value", "Footprint", "LCSC", "Fit"])
    for r in rows:
        refs = " ".join(x.strip() for x in r["Designator"].split(","))
        w.writerow([refs, r["Qty"], r["Value"], r["Footprint"].split(":")[-1], r["LCSC"],
                    "DNP" if r["DNP"].strip() else "yes"])
fit = sum(int(r["Qty"]) for r in rows if not r["DNP"].strip())
dnp = sum(int(r["Qty"]) for r in rows if r["DNP"].strip())
print(f"   {len(rows)} lines, {fit} fitted parts, {dnp} DNP")
PY

echo "-- ERC / DRC"
kcli sch erc --severity-all -o "$TMP/erc.rpt" "$SCH" >/dev/null
kcli pcb drc --refill-zones --schematic-parity --severity-all -o "$TMP/drc.rpt" "$PCB" >/dev/null
{
  echo "Checks for the files the docs were generated from ($(date -Iseconds))"
  echo "Git: $(git rev-parse --short HEAD 2>/dev/null || echo none)$( [ -n "$(git status --porcelain --untracked-files=no -- '*.kicad_*' 2>/dev/null)" ] && echo ' + uncommitted changes')"
  echo
  echo "ERC:"; grep -E '^\[' "$TMP/erc.rpt" | sed 's/(.*//; s/^/  /' | sort | uniq -c || echo "  clean"
  echo
  echo "DRC (zones refilled, schematic parity):"
  grep -E '^\*\* Found' "$TMP/drc.rpt" | sed 's/^\*\* /  /; s/ \*\*$//'
  grep -A1 -E '^\[' "$TMP/drc.rpt" | paste - - - 2>/dev/null | sed -E 's/^\[([a-z_]+)\].*; (error|warning)( \(excluded\))?.*/  \2\3  \1/' | sort | uniq -c || true
} > "$OUT/check.txt"
sed 's/^/   /' "$OUT/check.txt" | sed -n '3,40p'

rm -rf "$TMP"
echo "== done: $OUT"
