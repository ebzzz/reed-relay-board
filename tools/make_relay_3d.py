#!/usr/bin/env python3
"""Write the 3D model of the RFT RGT 13/1 reed relay as a coloured STEP file.

    tools/make_relay_3d.py            # -> relayctl.3dshapes/Relay_RGT13_DIL14.step

No CAD library needed: the model is built from axis-aligned boxes (body, pins,
pin-1 mark) and written straight to STEP AP214 with colours, which KiCad shows in
the 3D viewer and passes on in its own STEP export.

Coordinates are the footprint's: origin at pad 1, x to the right, KiCad 3D y up
(footprint y down), z up from the top of the board. Measure a relay and change
the numbers below if they differ.
"""
import math, os, sys

# --- dimensions (mm) -------------------------------------------------------------
BODY_X = (0.31, 7.31)      # 7.0 mm wide, centred between the pin rows (x 0 and 7.62)
BODY_Y = (-2.38, 17.62)    # 20.0 mm long, centred on the pin field (footprint y)
STANDOFF = 0.5             # gap between board and body
BODY_H = 5.0               # body height above the standoff (measured: 0.5 + 5.0 = 5.5 mm above board)
PITCH, ROW = 2.54, 7.62
PINS = [(0, 1), (0, 5), (1, 0), (1, 6)]   # (row, index): pads 2, 6 (left) and 14, 8 (right)
PIN_W, PIN_T = 0.5, 0.3    # lead cross section (along the row, across the row)
PIN_BELOW = 3.3            # lead length below the board top (1.6 mm board + 1.7 mm)
MARK = 1.0                 # pin-1 mark, square, at the pad-1 end of the body

BLACK, SILVER, GREY = (0.10, 0.10, 0.10), (0.80, 0.80, 0.82), (0.55, 0.55, 0.55)


def boxes():
    y0, y1 = -BODY_Y[1], -BODY_Y[0]                      # footprint y down -> 3D y up
    top = STANDOFF + BODY_H
    yield "body", (BODY_X[0], y0, STANDOFF, BODY_X[1], y1, top), BLACK
    for row, idx in PINS:
        x, y = row * ROW, -idx * PITCH
        yield f"pin_{x:.2f}_{y:.2f}", (x - PIN_T / 2, y - PIN_W / 2, -PIN_BELOW, x + PIN_T / 2, y + PIN_W / 2, STANDOFF + 0.5), SILVER
    mx, my = BODY_X[0] + 1.0, y1 - 1.0 - MARK             # near pad 1 (top-left in footprint view)
    yield "pin1_mark", (mx, my, top, mx + MARK, my + MARK, top + 0.05), GREY


class Step:
    def __init__(self):
        self.lines, self.n = [], 0

    def add(self, text):
        self.n += 1
        self.lines.append(f"#{self.n}={text};")
        return f"#{self.n}"

    def pt(self, p):
        return self.add("CARTESIAN_POINT('',(%s))" % ",".join(f"{c:.6f}" for c in p))

    def dir(self, d):
        return self.add("DIRECTION('',(%s))" % ",".join(f"{c:.6f}" for c in d))


def solid(st, name, b):
    x0, y0, z0, x1, y1, z1 = b
    P = {(i, j, k): (x1 if i else x0, y1 if j else y0, z1 if k else z0) for i in (0, 1) for j in (0, 1) for k in (0, 1)}
    V = {key: st.add(f"VERTEX_POINT('',{st.pt(p)})") for key, p in P.items()}
    edges = {}

    def edge(a, b):
        if (b, a) in edges: return f".F.", edges[(b, a)]
        if (a, b) not in edges:
            pa, pb = P[a], P[b]
            d = [pb[i] - pa[i] for i in range(3)]; L = math.sqrt(sum(c * c for c in d))
            line = st.add(f"LINE('',{st.pt(pa)},{st.add(f'VECTOR({chr(39)}{chr(39)},{st.dir([c / L for c in d])},{L:.6f})')})")
            edges[(a, b)] = st.add(f"EDGE_CURVE('',{V[a]},{V[b]},{line},.T.)")
        return ".T.", edges[(a, b)]

    # faces: corner loop counter-clockwise seen from outside, outward normal
    faces = [
        ([(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)], (0, 0, 1)),
        ([(0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 0, 0)], (0, 0, -1)),
        ([(1, 0, 0), (1, 1, 0), (1, 1, 1), (1, 0, 1)], (1, 0, 0)),
        ([(0, 0, 0), (0, 0, 1), (0, 1, 1), (0, 1, 0)], (-1, 0, 0)),
        ([(0, 1, 0), (0, 1, 1), (1, 1, 1), (1, 1, 0)], (0, 1, 0)),
        ([(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)], (0, -1, 0)),
    ]
    fids = []
    for loop, n in faces:
        a, b, c = (P[loop[i]] for i in range(3))   # check the winding gives the outward normal
        u = [b[i] - a[i] for i in range(3)]; v = [c[i] - b[i] for i in range(3)]
        cr = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
        assert all((cr[i] > 0) == (n[i] > 0) and (cr[i] < 0) == (n[i] < 0) for i in range(3)), (name, n)
        oes = []
        for i in range(4):
            sense, e = edge(loop[i], loop[(i + 1) % 4])
            oes.append(st.add(f"ORIENTED_EDGE('',*,*,{e},{sense})"))
        ref = [loop_c for loop_c in (1, 0, 0)] if n[0] == 0 else [0, 1, 0]
        plane = st.add(f"PLANE('',{st.add(f'AXIS2_PLACEMENT_3D({chr(39)}{chr(39)},{st.pt(P[loop[0]])},{st.dir(n)},{st.dir(ref)})')})")
        bound = st.add(f"FACE_OUTER_BOUND('',{st.add('EDGE_LOOP(' + chr(39) * 2 + ',(' + ','.join(oes) + '))')},.T.)")
        fids.append(st.add(f"ADVANCED_FACE('',({bound}),{plane},.T.)"))
    shell = st.add(f"CLOSED_SHELL('',({','.join(fids)}))")
    return st.add(f"MANIFOLD_SOLID_BREP('{name}',{shell})")


def write(path):
    st = Step()
    app = st.add("APPLICATION_CONTEXT('core data for automotive mechanical design processes')")
    st.add(f"APPLICATION_PROTOCOL_DEFINITION('international standard','automotive_design',2000,{app})")
    pc = st.add(f"PRODUCT_CONTEXT('',{app},'mechanical')")
    pdc = st.add(f"PRODUCT_DEFINITION_CONTEXT('part definition',{app},'design')")
    prod = st.add(f"PRODUCT('Relay_RGT13_DIL14','Relay_RGT13_DIL14','RFT RGT 13/1 reed relay',({pc}))")
    st.add(f"PRODUCT_RELATED_PRODUCT_CATEGORY('part',$,({prod}))")
    pdf = st.add(f"PRODUCT_DEFINITION_FORMATION('','',{prod})")
    pd = st.add(f"PRODUCT_DEFINITION('design','',{pdf},{pdc})")
    pds = st.add(f"PRODUCT_DEFINITION_SHAPE('','',{pd})")
    lu = st.add("(LENGTH_UNIT()NAMED_UNIT(*)SI_UNIT(.MILLI.,.METRE.))")
    au = st.add("(NAMED_UNIT(*)PLANE_ANGLE_UNIT()SI_UNIT($,.RADIAN.))")
    su = st.add("(NAMED_UNIT(*)SI_UNIT($,.STERADIAN.)SOLID_ANGLE_UNIT())")
    unc = st.add(f"UNCERTAINTY_MEASURE_WITH_UNIT(LENGTH_MEASURE(1.E-07),{lu},'distance_accuracy_value','confusion accuracy')")
    ctx = st.add(f"(GEOMETRIC_REPRESENTATION_CONTEXT(3)GLOBAL_UNCERTAINTY_ASSIGNED_CONTEXT(({unc}))"
                 f"GLOBAL_UNIT_ASSIGNED_CONTEXT(({lu},{au},{su}))REPRESENTATION_CONTEXT('Context #1','3D Context with UNIT and UNCERTAINTY'))")
    origin = st.add(f"AXIS2_PLACEMENT_3D('',{st.pt((0, 0, 0))},{st.dir((0, 0, 1))},{st.dir((1, 0, 0))})")
    solids, styled = [], []
    for name, b, rgb in boxes():
        s = solid(st, name, b); solids.append(s)
        col = st.add("COLOUR_RGB('',%.3f,%.3f,%.3f)" % rgb)
        fas = st.add(f"FILL_AREA_STYLE('',({st.add(f'FILL_AREA_STYLE_COLOUR({chr(39)}{chr(39)},{col})')}))")
        sss = st.add(f"SURFACE_SIDE_STYLE('',({st.add(f'SURFACE_STYLE_FILL_AREA({fas})')}))")
        psa = st.add(f"PRESENTATION_STYLE_ASSIGNMENT(({st.add(f'SURFACE_STYLE_USAGE(.BOTH.,{sss})')}))")
        styled.append(st.add(f"STYLED_ITEM('color',({psa}),{s})"))
    rep = st.add(f"ADVANCED_BREP_SHAPE_REPRESENTATION('Relay_RGT13_DIL14',({origin},{','.join(solids)}),{ctx})")
    st.add(f"SHAPE_DEFINITION_REPRESENTATION({pds},{rep})")
    st.add(f"MECHANICAL_DESIGN_GEOMETRIC_PRESENTATION_REPRESENTATION('',({','.join(styled)}),{ctx})")
    head = ["ISO-10303-21;", "HEADER;", "FILE_DESCRIPTION(('RFT RGT 13/1 reed relay, generated by tools/make_relay_3d.py'),'2;1');",
            "FILE_NAME('Relay_RGT13_DIL14.step','2026-12-30T00:00:00',(''),(''),'make_relay_3d.py','make_relay_3d.py','');",
            "FILE_SCHEMA(('AUTOMOTIVE_DESIGN { 1 0 10303 214 1 1 1 1 }'));", "ENDSEC;", "DATA;"]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write("\n".join(head + st.lines + ["ENDSEC;", "END-ISO-10303-21;", ""]))
    print(f"wrote {path}: {len(solids)} solids, body {BODY_X[1]-BODY_X[0]:.1f} x {BODY_Y[1]-BODY_Y[0]:.1f} x {BODY_H:.1f} mm")


if __name__ == "__main__":
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    write(sys.argv[1] if len(sys.argv) > 1 else os.path.join(root, "relayctl.3dshapes", "Relay_RGT13_DIL14.step"))
