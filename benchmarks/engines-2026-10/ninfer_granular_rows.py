#!/usr/bin/env python3
"""Convert ninfer-granular-sweep JSON -> nixconf ninferShapeTable + SHAPES rows.

Reads  results/ninfer-granular-sweep-2026-11-30.json
Writes results/ninfer-granular-sweep-2026-11-30.rows (nix literal lines).

ninferShapeTable row:  "<mid>|<C>x<ctxk>,..."  (k = floor(ctx/1000), the
display form `switch` validation matches; C descending per ctx group,
ctx ascending).
SHAPES row:  "<mid>|<ctx>:<C>:<peak>:<tps>,..."  (raw sweep table; the
matrix + tps_for_shape read these).
"""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).parent
SRC = ROOT / "results" / "ninfer-granular-sweep-2026-11-30.json"
OUT = SRC.with_suffix(".rows")


def main():
    data = json.loads(SRC.read_text())
    shape_rows, raw_rows = [], []
    for mid, per_ctx in data.items():
        table_cells, raw_cells = [], []
        for ctx_s in sorted(per_ctx, key=int):
            cell = per_ctx[ctx_s]
            if not cell:
                continue
            ctx = int(ctx_s)
            k = ctx // 1000
            table_cells.append(f"{cell['conc']}x{k}k")
            raw_cells.append(f"{ctx}:{cell['conc']}:{cell['peak_mib']}:{int(round(cell['tps']))}")
        if table_cells:
            # table: group by ctx ascending, C descending within a ctx —
            # the sweep records ONE max C per ctx, so per-ctx order is
            # ctx-ascending, one cell each.
            shape_rows.append(f'"{mid}|{",".join(table_cells)}"')
            raw_rows.append(f'"{mid}|{",".join(raw_cells)}"')
    OUT.write_text(
        "# ninferShapeTable rows (paste into default.nix):\n"
        + "\n".join(f"        {r}" for r in shape_rows)
        + "\n\n# SHAPES rows (paste into default.nix):\n"
        + "\n".join(f"            {r}" for r in raw_rows)
        + "\n")
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
