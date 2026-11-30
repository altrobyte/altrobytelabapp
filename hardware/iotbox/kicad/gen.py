# Altrobyte IoT Box brain board: one parts list -> KiCad schematic, PCB (placement, outline, silkscreen, GND planes),
# custom footprints and their 3D models. Run with KiCad's own Python (it has pcbnew):
#   "%LOCALAPPDATA%\Programs\KiCad\10.0\bin\python.exe" gen.py
# Layout = the 3D viewer (https://claude.ai/artifact/HZUgSNVjfyb5PqnTVoWJJn). Box 150 x 190 mm, front (sensor ports) at +y.
# Parts marked CHECK in the README use standard sizes: measure the real part before ordering PCBs.
import os, re, uuid, math, json
import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
KICAD = os.path.join(os.environ['LOCALAPPDATA'], 'Programs', 'KiCad', '10.0', 'share', 'kicad')
SYMS = os.path.join(KICAD, 'symbols')
FPS = os.path.join(KICAD, 'footprints')
LIB = os.path.join(HERE, 'Altrobyte.pretty')
M3D = os.path.join(HERE, '3d')
os.makedirs(LIB, exist_ok=True); os.makedirs(M3D, exist_ok=True)
X0, Y0 = 150.0, 150.0          # board centre on the KiCad page
W, D = 150.0, 190.0

# ======================================================================================================================
# 1. custom 3D models (VRML, units of 0.1 inch) and footprints
# ======================================================================================================================
COL = {'blue': (0.18, 0.49, 0.96), 'orange': (0.95, 0.44, 0.11), 'grey': (0.60, 0.64, 0.68), 'white': (0.92, 0.93, 0.94),
       'black': (0.07, 0.07, 0.08), 'purple': (0.61, 0.36, 0.90), 'red': (0.84, 0.15, 0.24), 'green': (0.12, 0.66, 0.33),
       'metal': (0.78, 0.80, 0.83), 'gold': (0.85, 0.70, 0.35), 'pcbblue': (0.11, 0.24, 0.56), 'dark': (0.11, 0.12, 0.14),
       'glass': (0.02, 0.03, 0.04), 'silver': (0.82, 0.83, 0.85)}
U = 1 / 2.54


def _mat(c, shiny=0.3):
    r, g, b = COL[c]
    return f'appearance Appearance {{ material Material {{ diffuseColor {r} {g} {b} specularColor 0.25 0.25 0.25 shininess {shiny} }} }}'


def vbox(x, y, z, sx, sy, sz, c):   # mm, footprint coords (y down), z = bottom of the box
    return (f'Transform {{ translation {x*U} {-y*U} {(z+sz/2)*U} children [ Shape {{ {_mat(c)} geometry Box {{ size {sx*U} {sy*U} {sz*U} }} }} ] }}')


def vcyl(x, y, z, d, h, c, shiny=0.3, n=28):   # vertical cylinder as a prism (KiCad reads face sets, not VRML Cylinder)
    pts = []
    for zz in (z, z + h):
        for i in range(n):
            a = 2 * math.pi * i / n
            pts.append(f'{(x + d / 2 * math.cos(a)) * U:.4f} {(-y + d / 2 * math.sin(a)) * U:.4f} {zz * U:.4f}')
    faces = [f'{i} {(i + 1) % n} {n + (i + 1) % n} {n + i} -1' for i in range(n)]
    faces.append(' '.join(str(n + i) for i in range(n)) + ' -1')
    faces.append(' '.join(str(i) for i in reversed(range(n))) + ' -1')
    return (f'Shape {{ {_mat(c, shiny)} geometry IndexedFaceSet {{ creaseAngle 0.6 solid FALSE '
            f'coord Coordinate {{ point [ {", ".join(pts)} ] }} coordIndex [ {" ".join(faces)} ] }} }}')


def wrl(name, parts):
    with open(os.path.join(M3D, name + '.wrl'), 'w') as f:
        f.write('#VRML V2.0 utf8\n' + '\n'.join(parts) + '\n')


def fp_write(name, body, model=None, descr='', attr='through_hole'):
    m = f'(model "${{KIPRJMOD}}/3d/{model}.wrl" (offset (xyz 0 0 0)) (scale (xyz 1 1 1)) (rotate (xyz 0 0 0)))' if model else ''
    txt = (f'(footprint "{name}" (version 20240108) (generator "altrobyte_gen") (layer "F.Cu") (descr "{descr}") (attr {attr})\n'
           f'  (property "Reference" "REF**" (at 0 0) (layer "F.Fab") (effects (font (size 1 1) (thickness 0.15))))\n'
           f'  (property "Value" "{name}" (at 0 1.5) (layer "F.Fab") (hide yes) (effects (font (size 1 1) (thickness 0.15))))\n'
           + body + '\n  ' + m + '\n)\n')
    with open(os.path.join(LIB, name + '.kicad_mod'), 'w') as f:
        f.write(txt)


def pad_th(num, x, y, size, drill, shape='circle'):
    return f'  (pad "{num}" thru_hole {shape} (at {x:.3f} {y:.3f}) (size {size} {size}) (drill {drill}) (layers "*.Cu" "*.Mask"))'


def circ(r, layer, w=0.15):
    return f'  (fp_circle (center 0 0) (end {r} 0) (stroke (width {w}) (type solid)) (layer "{layer}") (fill none))'


def rect(x1, y1, x2, y2, layer, w=0.15):
    return f'  (fp_rect (start {x1} {y1}) (end {x2} {y2}) (stroke (width {w}) (type solid)) (layer "{layer}") (fill none))'


# Panel-mount parts (2026-11-30, founder): the GX12 sockets, the knob pot and the power button go through a hole and are
# tightened with their nut; their solder cups / tags are wired underneath to the pads beside the hole (bottom silk names
# them). Nothing of them is soldered into the board itself.
def np_hole(d):
    return f'  (pad "" np_thru_hole circle (at 0 0) (size {d} {d}) (drill {d}) (layers "*.Cu" "*.Mask"))'


def wire_pads(names, x, pitch=2.54, lx=None):
    """A column of wire pads at x (pad 1 on top) with their names on the bottom silk."""
    n, out = len(names), []
    for k, nm in enumerate(names):
        y = (k - (n - 1) / 2) * pitch
        out.append(pad_th(k + 1, x, y, 2.0, 1.1, 'rect' if k == 0 else 'circle'))
        out.append(f'  (fp_text user "{nm}" (at {(lx if lx is not None else x + 3.2):.2f} {y:.2f}) (layer "B.SilkS") '
                   f'(effects (font (size 0.8 0.8) (thickness 0.13)) (justify mirror)))')
    return '\n'.join(out)


def vrow(names, x, pitch=2.54):
    return [vcyl(x, (k - (len(names) - 1) / 2) * pitch, -1.6 - 2, 1.0, 2, 'dark') for k in range(len(names))]   # wire stubs


# GX12 panel sockets: 12.2 mm hole (M12 thread, CHECK), the coloured ring is a printed washer under the nut
GX_HOLE = 12.2
for col in ('blue', 'orange'):
    body = np_hole(GX_HOLE) + '\n' + wire_pads(['GND', '5V', 'SIG'], 12.5)
    body += '\n' + circ(9.0, 'F.SilkS') + '\n' + circ(10.2, 'F.CrtYd', 0.05)
    fp_write(f'GX12_3P_{col}', body, f'gx12_3_{col}', 'GX12 3-pin panel socket in a 12.2 mm hole, wired to pads 1 GND, 2 5V, 3 signal (CHECK hole)')
    wrl(f'gx12_3_{col}', [vcyl(0, 0, 0, 20, 0.8, col), vcyl(0, 0, 0.8, 15, 2.4, 'metal', 0.6), vcyl(0, 0, 0.8, 12, 8, 'metal', 0.6),
                          vcyl(0, 0, 8.8, 10, 0.1, 'black'), vcyl(0, 0, -1.6 - 14, 11, 14, 'metal', 0.6)])
body = np_hole(GX_HOLE) + '\n' + wire_pads(['GND', '5V', 'SDA', 'SCL'], 12.5)
body += '\n' + circ(9.0, 'F.SilkS') + '\n' + circ(10.2, 'F.CrtYd', 0.05)
fp_write('GX12_4P_grey', body, 'gx12_4_grey', 'GX12 4-pin panel socket in a 12.2 mm hole: 1 GND, 2 5V, 3 SDA, 4 SCL (CHECK hole)')
wrl('gx12_4_grey', [vcyl(0, 0, 0, 20, 0.8, 'grey'), vcyl(0, 0, 0.8, 15, 2.4, 'metal', 0.6), vcyl(0, 0, 0.8, 12, 8, 'metal', 0.6),
                    vcyl(0, 0, 8.8, 10, 0.1, 'black'), vcyl(0, 0, -1.6 - 14, 11, 14, 'metal', 0.6)])

# Knob: a 16 mm panel pot (10k linear, M7 bush, 6 mm shaft) in a 7.2 mm hole with a 15 mm round knob; tags wired to the pads
body = np_hole(7.2) + '\n' + wire_pads(['3V3', 'W', 'GND'], 10.5) + '\n'
body += '\n' + circ(7.8, 'F.SilkS') + '\n' + circ(8.3, 'F.CrtYd', 0.05)
fp_write('Pot_Panel_16mm_Knob', body, 'pot_knob', '16 mm panel pot in a 7.2 mm hole, 15 mm knob, tags wired to pads 1 3V3, 2 wiper, 3 GND')
wrl('pot_knob', [vcyl(0, 0, 0, 9, 1.5, 'metal', 0.6), vcyl(0, 0, 1.5, 15, 13, 'dark', 0.4), vbox(0, -5, 14.5, 1, 4, 0.2, 'white'),
                 vcyl(0, 0, -1.6 - 9, 16, 9, 'metal', 0.6)])

# Power: a 16 mm latching metal push button with a 5 V LED ring (CHECK: buy the 5 V LED version, not 12 V or 220 V) in a
# 16.2 mm hole. Pads: 1 COM (battery in), 2 NO (switched battery), 3 LED+ (5 V), 4 LED- (GND).
body = np_hole(16.2) + '\n' + wire_pads(['BAT', 'ON', 'L+', 'L-'], 11.5) + '\n' + circ(9.6, 'F.SilkS') + '\n' + circ(9.9, 'F.CrtYd', 0.05)
fp_write('SW_Push16mm_LED_Panel', body, 'sw16_led', '16 mm latching push button with LED ring, panel mount, wired to pads (CHECK 5 V LED)')
wrl('sw16_led', [vcyl(0, 0, 0, 18.5, 1.8, 'metal', 0.7), vcyl(0, 0, 1.8, 12.5, 1.2, 'green', 0.5), vcyl(0, 0, 1.85, 10.5, 1.4, 'metal', 0.7),
                 vcyl(0, 0, -1.6 - 24, 15, 24, 'metal', 0.6)])

# patch sockets: 2 mm (signals) on an M3 stud, 4 mm (power) on an M4 stud (CHECK with the sockets bought)
for col in ('white', 'blue', 'orange', 'black', 'purple'):
    fp_write(f'Patch2mm_{col}', pad_th(1, 0, 0, 5.0, 3.2) + '\n' + circ(2.9, 'F.SilkS') + '\n' + circ(3.2, 'F.CrtYd', 0.05),
             f'patch2_{col}', '2 mm patch socket, panel/PCB stud (CHECK)')
    wrl(f'patch2_{col}', [vcyl(0, 0, 0, 5.4, 3, col), vcyl(0, 0, 3, 2.4, 0.05, 'gold', 0.8), vcyl(0, 0, 3.02, 2.0, 0.05, 'black')])
for col in ('red', 'green'):
    fp_write(f'Patch4mm_{col}', pad_th(1, 0, 0, 7.5, 4.3) + '\n' + circ(5.3, 'F.SilkS') + '\n' + circ(5.6, 'F.CrtYd', 0.05),
             f'patch4_{col}', '4 mm power socket (5V and motor outputs) (CHECK)')
    wrl(f'patch4_{col}', [vcyl(0, 0, 0, 10, 4.5, col), vcyl(0, 0, 4.5, 6.2, 0.05, 'gold', 0.8), vcyl(0, 0, 4.52, 4, 0.05, 'black')])

# ESP32 DevKit 30-pin (DOIT layout) in two 1x15 female headers, 25.4 mm apart (CHECK the module), USB towards -x
DK_L = ['EN', 'VP', 'VN', 'D34', 'D35', 'D32', 'D33', 'D25', 'D26', 'D27', 'D14', 'D12', 'D13', 'GND', 'VIN']
DK_R = ['D23', 'D22', 'TX0', 'RX0', 'D21', 'D19', 'D18', 'D5', 'TX2', 'RX2', 'D4', 'D2', 'D15', 'GND', '3V3']
# each side is a 2x15 female header: the inner row holds the DevKit, the outer row (same pins) is for jumper wires.
# Two rows = 30 solder joints a side, so the header does not tear off when the DevKit is pulled out.
pads, labels = [], []
for k in range(15):   # pin k+1 (left column) on the back rows; VIN (pin 15) at the USB end
    x = -17.78 + (14 - k) * 2.54
    pads.append(pad_th(k + 1, x, -12.7, 1.6, 1.0, 'circle' if k else 'rect'))
    pads.append(pad_th(k + 1, x, -15.24, 1.6, 1.0))
    labels.append(f'  (fp_text user "{DK_L[k]}" (at {x:.2f} -17.6 90) (layer "F.SilkS") (effects (font (size 0.9 0.9) (thickness 0.14)) (justify left)))')
for j in range(15):   # pins 16..30 (right column) on the front rows; 3V3 (pin 30) at the USB end
    x = -17.78 + (14 - j) * 2.54
    pads.append(pad_th(16 + j, x, 12.7, 1.6, 1.0))
    pads.append(pad_th(16 + j, x, 15.24, 1.6, 1.0))
    labels.append(f'  (fp_text user "{DK_R[j]}" (at {x:.2f} 17.6 90) (layer "F.SilkS") (effects (font (size 0.9 0.9) (thickness 0.14)) (justify right)))')
body = '\n'.join(pads + labels) + '\n' + rect(-25.5, -14, 25.5, 14, 'F.Fab') + '\n' + rect(-19.6, -16.6, 19.6, 16.6, 'F.SilkS') + \
    '\n' + rect(-26, -21.6, 26, 21.6, 'F.CrtYd', 0.05)
fp_write('ESP32_DevKit_30P', body, 'devkit', 'ESP32 DevKit V1 30-pin (DOIT) on 2x 2x15 female headers: inner row DevKit, outer row jumper access')
wrl('devkit', [vbox(0, -13.97, 0, 38.6, 5.1, 8.5, 'black'), vbox(0, 13.97, 0, 38.6, 5.1, 8.5, 'black'),
               vbox(0, 0, 8.5, 51, 28, 1.6, 'dark'), vbox(15, 0, 10.1, 18, 18, 0.8, 'dark'), vbox(15, 0, 10.9, 15.5, 16, 2.6, 'silver'),
               vbox(-24, 0, 10.1, 6, 8, 3, 'metal'), vbox(-19, -9, 10.1, 3.5, 3, 1.4, 'black'), vbox(-19, 9, 10.1, 3.5, 3, 1.4, 'black'),
               vbox(-10, 0, 10.1, 5, 5, 1, 'black')])

# 1.3" OLED (SH1106, I2C) on a 1x4 socket: GND VCC SCL SDA
body = '\n'.join(pad_th(i + 1, -3.81 + i * 2.54, -15, 1.7, 1.0, 'rect' if i == 0 else 'circle') for i in range(4))
body += '\n' + rect(-17.5, -17, 17.5, 17, 'F.SilkS') + '\n' + rect(-18, -17.5, 18, 17.5, 'F.CrtYd', 0.05)
fp_write('OLED_1.3in_I2C', body, 'oled', '1.3 inch I2C OLED module on a 1x4 female header')
wrl('oled', [vbox(0, -15, 0, 10.2, 2.5, 8.5, 'black'), vbox(0, 0, 8.5, 35, 34, 1.6, 'pcbblue'), vbox(0, 1, 10.1, 30, 20, 1.4, 'glass')])

# 5 V buck-boost module (in: 3-8 V, out 5 V 1-2 A) on 4 pins: VIN GND VOUT EN (CHECK the module's pinout), under the board
body = '\n'.join(pad_th(i + 1, -3.81 + i * 2.54, 0, 1.7, 1.0, 'rect' if i == 0 else 'circle') for i in range(4))
body += '\n' + rect(-7, -9, 7, 9, 'F.SilkS') + '\n' + rect(-7.5, -9.5, 7.5, 9.5, 'F.CrtYd', 0.05)
fp_write('Module_BuckBoost_5V', body, 'buckboost', '5V buck-boost module, 4 pins (CHECK)')
wrl('buckboost', [vbox(0, 0, 0, 10.2, 2.5, 8.5, 'black'), vbox(0, 0, 8.5, 13, 18, 1.6, 'pcbblue'), vbox(0, 2, 10.1, 6, 6, 3.5, 'dark')])

# DRV8833 motor driver module (the black 2-channel board sold by Zbotic, 2026-11-30) on two 1x6 female headers. Pin
# order from the seller's label photo, top view: left IN4 IN3 GND VCC IN2 IN1, right EEP OUT1 OUT2 OUT3 OUT4 ULT.
# Row spacing 15.24 mm is estimated from the photo: CHECK with a ruler on the real module before ordering.
DRV_L = ['IN4', 'IN3', 'GND', 'VCC', 'IN2', 'IN1']
DRV_R = ['EEP', 'OUT1', 'OUT2', 'OUT3', 'OUT4', 'ULT']
pads, labels = [], []
for i in range(6):
    y = -6.35 + i * 2.54
    pads.append(pad_th(i + 1, -7.62, y, 1.6, 1.0, 'rect' if i == 0 else 'circle'))
    pads.append(pad_th(i + 7, 7.62, y, 1.6, 1.0))
    labels.append(f'  (fp_text user "{DRV_L[i]}" (at -5.9 {y:.2f}) (layer "F.SilkS") (effects (font (size 0.8 0.8) (thickness 0.13)) (justify left)))')
    labels.append(f'  (fp_text user "{DRV_R[i]}" (at 5.9 {y:.2f}) (layer "F.SilkS") (effects (font (size 0.8 0.8) (thickness 0.13)) (justify right)))')
body = '\n'.join(pads + labels) + '\n' + rect(-9.3, -8.5, 9.3, 8.5, 'F.SilkS') + '\n' + rect(-9.8, -9, 9.8, 9, 'F.CrtYd', 0.05)
body += '\n  (fp_text user "DRV8833" (at 0 -7.6) (layer "F.SilkS") (effects (font (size 0.9 0.9) (thickness 0.15))))'
fp_write('Module_DRV8833', body, 'drv8833', 'DRV8833 2-channel motor driver module on 2x 1x6 female headers (CHECK)')
wrl('drv8833', [vbox(-7.62, 0, 0, 2.5, 15.2, 8.5, 'black'), vbox(7.62, 0, 0, 2.5, 15.2, 8.5, 'black'),
                vbox(0, 0, 8.5, 18.5, 16.5, 1.6, 'black'), vbox(0, 0, 10.1, 5, 4.4, 1.0, 'dark'),
                vbox(-3.5, 4.5, 10.1, 2, 1.25, 0.8, 'gold'), vbox(3.5, 4.5, 10.1, 2, 1.25, 0.8, 'gold')])

# the hole the wheel motors' leads come up through (from inside the box to the M sockets)
fp_write('MotorLeadHole_10mm', '  (pad "" np_thru_hole circle (at 0 0) (size 10 10) (drill 10) (layers "*.Cu" "*.Mask"))\n' + circ(5.6, 'F.SilkS'),
         None, 'Hole for the wheel motor leads', 'exclude_from_pos_files exclude_from_bom')

# ======================================================================================================================
# 2. the parts list: ref, symbol, value, footprint, place (x, y as in the 3D viewer: y = front), rotation, side, pins -> nets
# ======================================================================================================================
parts = []


def P(ref, sym, val, fp, x, y, rot=0, side='F', pins=None, grp='misc', center=True):
    parts.append(dict(ref=ref, sym=sym, val=val, fp=fp, x=x, y=y, rot=rot, side=side, pins=pins or {}, grp=grp, center=center))


R0805, C0805, F1206 = 'Resistor_SMD:R_0805_2012Metric', 'Capacitor_SMD:C_0805_2012Metric', 'Fuse:Fuse_1206_3216Metric'
PX = [-50, -17, 17, 50]
GPIO = [32, 33, 34, 35, 25, 26, 27, 13]
PATCH_P = [(-1, 14), (13, 14), (27, 14), (41, 14), (-1, 34), (13, 34), (27, 34), (41, 34)]

# ESP32 DevKit
dk = {}
for k, n in enumerate(DK_L):
    dk[str(k + 1)] = {'VN': 'BATSENSE', 'D34': 'IO34', 'D35': 'IO35', 'D32': 'IO32', 'D33': 'IO33', 'D25': 'IO25', 'D26': 'IO26',
                      'D27': 'IO27', 'D13': 'IO13', 'GND': 'GND', 'VIN': '+5V'}.get(n)
for j, n in enumerate(DK_R):
    dk[str(16 + j)] = {'D22': 'SCL', 'D21': 'SDA', 'D19': 'IO19', 'D18': 'IO18', 'TX2': 'IO17', 'RX2': 'IO16', 'D4': 'NFAULT',
                       'GND': 'GND', '3V3': '+3V3'}.get(n)
P('U1', 'Altrobyte:ESP32_DevKit_30P', 'ESP32 DevKit V1 (30-pin)', 'Altrobyte:ESP32_DevKit_30P', -38, -45, 0, 'F', dk, 'esp', False)

# ports P1-P8: GPIO -> 330R -> signal -> GX12 pin 3 and the 2 mm patch socket; 5 V through a 500 mA polyfuse
for i in range(8):
    n = i + 1
    col = 'blue' if i < 4 else 'orange'
    gx, gy = (PX[i], 78) if i < 4 else (PX[i - 4], -78)
    hx, hy = PATCH_P[i]
    P(f'J{n}', 'Connector_Generic:Conn_01x03', f'P{n} GX12-3', f'Altrobyte:GX12_3P_{col}', gx, gy, 0, 'F',
      {'1': 'GND', '2': f'V5_P{n}', '3': f'SIG{n}'}, 'ports', False)
    P(f'F{n}', 'Device:Polyfuse', '500mA', F1206, gx + 14, gy + (-8 if i < 4 else 8), 90, 'B', {'1': '+5V', '2': f'V5_P{n}'}, 'ports')
    P(f'R{n}', 'Device:R', '330', R0805, hx + 6, hy, 90, 'B', {'1': f'IO{GPIO[i]}', '2': f'SIG{n}'}, 'ports')
    P(f'H{n}', 'Connector_Generic:Conn_01x01', f'P{n} patch', f'Altrobyte:Patch2mm_{col}', hx, hy, 0, 'F', {'1': f'SIG{n}'}, 'patch', False)

# I2C port (GX12 4-pin, so a 3-pin cable cannot go in) and the OLED
P('J9', 'Connector_Generic:Conn_01x04', 'I2C GX12-4', 'Altrobyte:GX12_4P_grey', 62, -20, 180, 'F', {'1': 'GND', '2': 'V5_I2C', '3': 'SDA', '4': 'SCL'}, 'i2c', False)
P('F9', 'Device:Polyfuse', '500mA', F1206, 62, -33, 0, 'B', {'1': '+5V', '2': 'V5_I2C'}, 'i2c')
P('R9', 'Device:R', '4k7', R0805, 47, -34, 90, 'B', {'1': '+3V3', '2': 'SDA'}, 'i2c')
P('R10', 'Device:R', '4k7', R0805, 51, -34, 90, 'B', {'1': '+3V3', '2': 'SCL'}, 'i2c')
P('J10', 'Connector_Generic:Conn_01x04', 'OLED 1.3in SH1106', 'Altrobyte:OLED_1.3in_I2C', 22, -47, 0, 'F', {'1': 'GND', '2': '+3V3', '3': 'SCL', '4': 'SDA'}, 'i2c', False)

# patch power: GND x2 (2 mm black), 5 V (4 mm red, polyfuse)
P('H20', 'Connector_Generic:Conn_01x01', 'GND', 'Altrobyte:Patch2mm_black', -1, 53, 0, 'F', {'1': 'GND'}, 'patch', False)
P('H21', 'Connector_Generic:Conn_01x01', 'GND', 'Altrobyte:Patch2mm_black', 13, 53, 0, 'F', {'1': 'GND'}, 'patch', False)
P('H22', 'Connector_Generic:Conn_01x01', '5V (4 mm)', 'Altrobyte:Patch4mm_red', 33, 53, 0, 'F', {'1': 'P5V'}, 'patch', False)
P('F10', 'Device:Polyfuse', '500mA', F1206, 33, 44, 0, 'B', {'1': '+5V', '2': 'P5V'}, 'patch')

# built-ins, each with its white 2 mm socket
P('H11', 'Connector_Generic:Conn_01x01', 'LED', 'Altrobyte:Patch2mm_white', -63.5, 20.5, 0, 'F', {'1': 'BI_LED'}, 'builtin', False)
P('R11', 'Device:R', '220', R0805, -69.5, 26, 0, 'B', {'1': 'BI_LED', '2': 'LED_A'}, 'builtin')
P('D11', 'Device:LED', 'Red 5 mm', 'LED_THT:LED_D5.0mm', -63.5, 9.5, 0, 'F', {'1': 'GND', '2': 'LED_A'}, 'builtin')
P('H12', 'Connector_Generic:Conn_01x01', 'BUZZER', 'Altrobyte:Patch2mm_white', -43.5, 20.5, 0, 'F', {'1': 'BI_BUZ'}, 'builtin', False)
P('R12', 'Device:R', '1k', R0805, -48, 27, 90, 'B', {'1': 'BI_BUZ', '2': 'BUZ_B'}, 'builtin')
P('Q1', 'Transistor_BJT:MMBT3904', 'MMBT3904', 'Package_TO_SOT_SMD:SOT-23', -53, 27, 0, 'B', {'B': 'BUZ_B', 'E': 'GND', 'C': 'BUZ_C'}, 'builtin')
P('BZ1', 'Device:Buzzer', 'Buzzer 12 mm', 'Buzzer_Beeper:Buzzer_12x9.5RM7.6', -43.5, 9.5, 0, 'F', {'1': 'BUZ_C', '2': '+5V'}, 'builtin')
P('D12', 'Device:D', '1N4148W', 'Diode_SMD:D_SOD-123', -58, 27, 90, 'B', {'1': '+5V', '2': 'BUZ_C'}, 'builtin')
P('H13', 'Connector_Generic:Conn_01x01', 'BUTTON', 'Altrobyte:Patch2mm_white', -23.5, 20.5, 0, 'F', {'1': 'BI_BTN'}, 'builtin', False)
P('R13', 'Device:R', '10k', R0805, -33, 27, 0, 'B', {'1': '+3V3', '2': 'BI_BTN'}, 'builtin')
P('C13', 'Device:C', '100n', C0805, -28, 27, 0, 'B', {'1': 'BI_BTN', '2': 'GND'}, 'builtin')
P('SW3', 'Switch:SW_Push', 'Button 12 mm', 'Button_Switch_THT:SW_PUSH-12mm', -23.5, 9.5, 0, 'F', {'1': 'BI_BTN', '2': 'GND'}, 'builtin')
P('H14', 'Connector_Generic:Conn_01x01', 'KNOB', 'Altrobyte:Patch2mm_white', -63.5, 50, 0, 'F', {'1': 'BI_POT'}, 'builtin', False)
P('RV1', 'Device:R_Potentiometer', '10k', 'Altrobyte:Pot_Panel_16mm_Knob', -63.5, 37.5, 0, 'F', {'1': '+3V3', '2': 'BI_POT', '3': 'GND'}, 'builtin', False)
P('H15', 'Connector_Generic:Conn_01x01', 'LIGHT', 'Altrobyte:Patch2mm_white', -43.5, 50, 0, 'F', {'1': 'BI_LDR'}, 'builtin', False)
P('R15', 'Device:R_Photo', 'LDR 5 mm', 'OptoDevice:R_LDR_5.1x4.3mm_P3.4mm_Vertical', -43.5, 37.5, 0, 'F', {'1': '+3V3', '2': 'BI_LDR'}, 'builtin')
P('R16', 'Device:R', '10k', R0805, -44, 56, 0, 'B', {'1': 'BI_LDR', '2': 'GND'}, 'builtin')
P('H16', 'Connector_Generic:Conn_01x01', 'TEMP', 'Altrobyte:Patch2mm_white', -23.5, 50, 0, 'F', {'1': 'BI_TMP'}, 'builtin', False)
P('R17', 'Device:R', '10k', R0805, -27, 56, 0, 'B', {'1': '+3V3', '2': 'BI_TMP'}, 'builtin')
P('TH1', 'Device:Thermistor_NTC', 'NTC 10k', 'Resistor_THT:R_Axial_DIN0204_L3.6mm_D1.6mm_P2.54mm_Vertical', -23.5, 37.5, 0, 'F', {'1': 'BI_TMP', '2': 'GND'}, 'builtin')

# motor: GPIO16-19 -> 330R -> DIP switch (ON = AUTO) -> IN1-IN4, which are also 2 mm patch sockets; DRV8833 -> 4 mm sockets
for k in range(4):
    P(f'R{20 + k}', 'Device:R', '330', R0805, 19 + k * 4, -27, 90, 'B', {'1': f'IO{16 + k}', '2': f'DIN{k + 1}'}, 'motor')
    P(f'H{30 + k}', 'Connector_Generic:Conn_01x01', f'IN{k + 1}', 'Altrobyte:Patch2mm_purple', 57, 10 + k * 13, 0, 'F', {'1': f'IN{k + 1}'}, 'motor', False)
    P(f'H{34 + k}', 'Connector_Generic:Conn_01x01', ['M1A', 'M1B', 'M2A', 'M2B'][k] + ' (4 mm)', 'Altrobyte:Patch4mm_green', 68, 10 + k * 14, 0, 'F',
      {'1': ['M1A', 'M1B', 'M2A', 'M2B'][k]}, 'motor', False)
P('SW2', 'Switch:SW_DIP_x04', 'DIP x4: ON = AUTO', 'Button_Switch_THT:SW_DIP_SPSTx04_Slide_9.78x12.34mm_W7.62mm_P2.54mm', 25, -18, 90, 'F',
  {'1': 'DIN1', '2': 'DIN2', '3': 'DIN3', '4': 'DIN4', '8': 'IN1', '7': 'IN2', '6': 'IN3', '5': 'IN4'}, 'motor')
# DRV8833 as a plug-in module (no fine-pitch soldering). Placed so its pins sit on the ESP32's 2.54 mm grid.
P('U3', 'Connector_Generic:Conn_01x12', 'DRV8833 module', 'Altrobyte:Module_DRV8833', 2.64, -17.695, 0, 'F',
  {'1': 'IN4', '2': 'IN3', '3': 'GND', '4': 'VBAT', '5': 'IN2', '6': 'IN1',
   '7': 'NSLEEP', '8': 'M1A', '9': 'M1B', '10': 'M2A', '11': 'M2B', '12': 'NFAULT'}, 'motor')
P('C20', 'Device:C', '10u', C0805, 0, -22, 90, 'B', {'1': 'VBAT', '2': 'GND'}, 'motor')
P('C21', 'Device:C', '100n', C0805, 3, -22, 90, 'B', {'1': 'VBAT', '2': 'GND'}, 'motor')
P('R24', 'Device:R', '10k', R0805, 2, -14, 90, 'B', {'1': '+3V3', '2': 'NSLEEP'}, 'motor')
P('R25', 'Device:R', '10k', R0805, 5, -14, 90, 'B', {'1': '+3V3', '2': 'NFAULT'}, 'motor')
P('D20', 'Device:LED', 'Amber 3 mm', 'LED_THT:LED_D3.0mm', 40, -18, 0, 'F', {'1': 'GND', '2': 'MOTLED_A'}, 'motor')
P('R26', 'Device:R', '1k', R0805, 40, -25, 0, 'B', {'1': 'VBAT', '2': 'MOTLED_A'}, 'motor')
P('H40', None, 'Motor lead hole', 'Altrobyte:MotorLeadHole_10mm', 58, 63, 0, 'F', {}, 'motor', False)

# power: 4xAA in -> switch -> VBAT (motors) and a 5 V buck-boost -> Schottky -> +5V (USB also feeds +5V through the DevKit)
P('J11', 'Connector_Generic:Conn_01x02', '4xAA (JST XH)', 'Connector_JST:JST_XH_B2B-XH-A_1x02_P2.50mm_Vertical', 63, -5, 0, 'B', {'1': 'VBAT_IN', '2': 'GND'}, 'power')
# ON/OFF: 16 mm latching button with a 5 V LED ring; the ring is the power light (on whenever there is 5 V: battery or USB)
P('SW1', 'Connector_Generic:Conn_01x04', 'ON/OFF 16 mm latching, 5V LED', 'Altrobyte:SW_Push16mm_LED_Panel', -62, -12.5, 0, 'F',
  {'1': 'VBAT_IN', '2': 'VBAT', '3': '+5V', '4': 'GND'}, 'power', False)
P('U2', 'Connector_Generic:Conn_01x04', '5V buck-boost module', 'Altrobyte:Module_BuckBoost_5V', -20, -9, 0, 'B', {'1': 'VBAT', '2': 'GND', '3': 'V5BB'}, 'power')
P('D1', 'Device:D_Schottky', 'SS34', 'Diode_SMD:D_SMA', -7, -9, 0, 'B', {'1': '+5V', '2': 'V5BB'}, 'power')
P('C1', 'Device:C', '22u', C0805, -10, -14, 0, 'B', {'1': '+5V', '2': 'GND'}, 'power')
P('C2', 'Device:C', '22u', C0805, -30, -13, 0, 'B', {'1': 'VBAT', '2': 'GND'}, 'power')
P('R31', 'Device:R', '100k', R0805, -50, -28, 0, 'B', {'1': 'VBAT', '2': 'BATSENSE'}, 'power')
P('R32', 'Device:R', '47k', R0805, -45, -28, 0, 'B', {'1': 'BATSENSE', '2': 'GND'}, 'power')
for i, net in enumerate(['GND', '+5V', '+3V3']):
    P(f'TP{i + 1}', 'Connector:TestPoint', net, 'TestPoint:TestPoint_Pad_D2.0mm', -38 + i * 9, -20, 0, 'F', {'1': net}, 'power')
for i, (sx, sy) in enumerate([(-1, -1), (1, -1), (-1, 1), (1, 1)]):
    P(f'MH{i + 1}', None, 'M3', 'MountingHole:MountingHole_3.2mm_M3', sx * 67, sy * 87, 0, 'F', {}, 'power', False)

# the port resistors share refs R1-R8 with power parts above: renumber the power ones
seen = {}
for p in parts:
    if p['ref'] in seen:
        p['ref'] = p['ref'].replace('R', 'R5', 1) if p['ref'].startswith('R') else p['ref'] + 'b'
    seen[p['ref']] = 1

# ======================================================================================================================
# 3. schematic (symbols from KiCad's libraries, a net label on every pin; blocks by function)
# ======================================================================================================================
def sexp_parse(s):
    toks = re.findall(r'\(|\)|"(?:[^"\\]|\\.)*"|[^\s()]+', s)
    stack = [[]]
    for t in toks:
        if t == '(':
            stack.append([])
        elif t == ')':
            x = stack.pop(); stack[-1].append(x)
        else:
            stack[-1].append(t)
    return stack[0]


def sexp_str(x, ind=0):
    if isinstance(x, list):
        inner = ' '.join(sexp_str(i, ind + 1) for i in x)
        return '(' + inner + ')'
    return x


_libcache = {}


def lib_symbol(lib, name):
    if lib not in _libcache:
        with open(os.path.join(SYMS, lib + '.kicad_sym'), encoding='utf-8') as f:
            tree = sexp_parse(f.read())[0]
        _libcache[lib] = {s[1].strip('"'): s for s in tree if isinstance(s, list) and s and s[0] == 'symbol'}
    syms = _libcache[lib]
    s = [list(x) if isinstance(x, list) else x for x in syms[name]]
    ext = next((x for x in s if isinstance(x, list) and x[0] == 'extends'), None)
    if ext:   # inherit the parent's drawing and pins, keep this symbol's properties
        parent = lib_symbol(lib, ext[1].strip('"'))
        props = [x for x in s if isinstance(x, list) and x[0] == 'property']
        pname = ext[1].strip('"')
        body = []
        for x in parent[2:]:
            if isinstance(x, list) and x[0] == 'property':
                continue
            if isinstance(x, list) and x[0] == 'symbol':
                x = ['symbol', x[1].replace(pname, name, 1)] + x[2:]
            body.append(x)
        s = ['symbol', f'"{name}"'] + [x for x in parent[2:] if not (isinstance(x, list) and x[0] in ('property', 'symbol'))
                                       and not (isinstance(x, list) and x[0] == 'extends')]
        s = [y for y in s if not (isinstance(y, list) and y[0] in ('property', 'symbol'))]
        s += props + [b for b in body if isinstance(b, list) and b[0] == 'symbol']
    return s


def sym_pins(s):
    out = []

    def walk(x):
        for y in x:
            if isinstance(y, list):
                if y and y[0] == 'pin':
                    at = next(z for z in y if isinstance(z, list) and z[0] == 'at')
                    ln = next((z for z in y if isinstance(z, list) and z[0] == 'length'), ['length', '2.54'])
                    nm = next(z for z in y if isinstance(z, list) and z[0] == 'name')[1].strip('"')
                    no = next(z for z in y if isinstance(z, list) and z[0] == 'number')[1].strip('"')
                    out.append(dict(x=float(at[1]), y=float(at[2]), a=float(at[3]) if len(at) > 3 else 0.0, name=nm, num=no))
                else:
                    walk(y)
    walk(s)
    return out


def devkit_symbol():
    pins = []
    for k, n in enumerate(DK_L):
        pins.append(f'(pin bidirectional line (at -15.24 {17.78 - k * 2.54:.2f} 0) (length 2.54) (name "{n}" (effects (font (size 1.27 1.27)))) (number "{k + 1}" (effects (font (size 1.27 1.27)))))')
    for j, n in enumerate(DK_R):
        pins.append(f'(pin bidirectional line (at 15.24 {17.78 - j * 2.54:.2f} 180) (length 2.54) (name "{n}" (effects (font (size 1.27 1.27)))) (number "{16 + j}" (effects (font (size 1.27 1.27)))))')
    txt = ('(symbol "ESP32_DevKit_30P" (pin_names (offset 1.016)) (exclude_from_sim no) (in_bom yes) (on_board yes) '
           '(property "Reference" "U" (at 0 21.59 0) (effects (font (size 1.27 1.27)))) '
           '(property "Value" "ESP32_DevKit_30P" (at 0 -21.59 0) (effects (font (size 1.27 1.27)))) '
           '(property "Footprint" "Altrobyte:ESP32_DevKit_30P" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes))) '
           '(property "Datasheet" "" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes))) '
           '(symbol "ESP32_DevKit_30P_0_1" (rectangle (start -12.7 20.32) (end 12.7 -20.32) (stroke (width 0.254) (type default)) (fill (type background)))) '
           '(symbol "ESP32_DevKit_30P_1_1" ' + ' '.join(pins) + '))')
    return sexp_parse(txt)[0]


def sym_for(p):
    lib, name = p['sym'].split(':')
    return devkit_symbol() if lib == 'Altrobyte' else lib_symbol(lib, name)


# lay the blocks out on an A2 sheet
GROUPS = {'esp': (40, 40, 1), 'power': (40, 120, 4), 'ports': (150, 40, 8), 'patch': (150, 200, 6), 'i2c': (40, 230, 4),
          'builtin': (300, 200, 6), 'motor': (300, 40, 5), 'misc': (40, 300, 6)}
SLOT_W, SLOT_H = 26.0, 22.0
gcount = {}
sch_items, lib_used = [], {}
root_uuid = str(uuid.uuid4())
U_ = lambda: str(uuid.uuid4())
snap = lambda v: round(v / 1.27) * 1.27

for p in parts:
    if not p['sym']:
        continue
    s = sym_for(p)
    lib_used[p['sym']] = s
    gx, gy, cols = GROUPS[p['grp']]
    n = gcount.get(p['grp'], 0); gcount[p['grp']] = n + 1
    big = p['sym'].startswith('Altrobyte') or 'DRV8833' in p['sym']
    sx = snap(gx + (n % cols) * SLOT_W * (2.6 if big else 1)); sy = snap(gy + (n // cols) * SLOT_H * (2.2 if big else 1))
    if big:
        sx, sy = snap(gx + 20), snap(gy + 25)
        if p['grp'] == 'motor':
            sx, sy = snap(gx + 60), snap(gy + 60)
    pins = sym_pins(s)
    pin_uuids = ' '.join(f'(pin "{q["num"]}" (uuid "{U_()}"))' for q in {q['num']: q for q in pins}.values())
    sch_items.append(
        f'(symbol (lib_id "{p["sym"]}") (at {sx:.2f} {sy:.2f} 0) (unit 1) (exclude_from_sim no) (in_bom yes) (on_board yes) (dnp no) (uuid "{U_()}") '
        f'(property "Reference" "{p["ref"]}" (at {sx:.2f} {sy - 6:.2f} 0) (effects (font (size 1.27 1.27)))) '
        f'(property "Value" "{p["val"]}" (at {sx:.2f} {sy + 6:.2f} 0) (effects (font (size 1.27 1.27)))) '
        f'(property "Footprint" "{p["fp"]}" (at {sx:.2f} {sy:.2f} 0) (effects (font (size 1.27 1.27)) (hide yes))) '
        f'(property "Datasheet" "" (at {sx:.2f} {sy:.2f} 0) (effects (font (size 1.27 1.27)) (hide yes))) '
        f'{pin_uuids} (instances (project "iotbox" (path "/{root_uuid}" (reference "{p["ref"]}") (unit 1)))))')
    p['_pins'] = pins
    for q in pins:
        net = p['pins'].get(q['num'], p['pins'].get(q['name']))
        q['net'] = net
        px_, py_ = sx + q['x'], sy - q['y']
        if not net:
            sch_items.append(f'(no_connect (at {px_:.2f} {py_:.2f}) (uuid "{U_()}"))')
            continue
        dx, dy = -math.cos(math.radians(q['a'])), math.sin(math.radians(q['a']))
        ex, ey = px_ + dx * 2.54, py_ + dy * 2.54
        sch_items.append(f'(wire (pts (xy {px_:.2f} {py_:.2f}) (xy {ex:.2f} {ey:.2f})) (stroke (width 0) (type default)) (uuid "{U_()}"))')
        ang = {(-1, 0): 180, (1, 0): 0, (0, -1): 90, (0, 1): 270}[(round(dx), round(dy))]
        just = 'right' if ang == 180 else 'left'
        sch_items.append(f'(label "{net}" (at {ex:.2f} {ey:.2f} {ang if ang in (0, 180) else (90 if ang == 90 else 270)}) '
                         f'(effects (font (size 1.0 1.0)) (justify {just} bottom)) (uuid "{U_()}"))')

libsyms = []
for name, s in lib_used.items():
    s2 = list(s); s2[1] = f'"{name}"'
    libsyms.append(sexp_str(s2))
titles = ' '.join(f'(text "{t}" (exclude_from_sim no) (at {x} {y} 0) (effects (font (size 3 3) (bold yes)) (justify left bottom)) (uuid "{U_()}"))'
                  for t, x, y in [('ESP32 DevKit', 40, 30), ('Power: 4xAA, switch, 5V buck-boost, USB', 40, 112), ('Ports P1-P8 (GX12 3-pin) + patch', 150, 30),
                                  ('Patch sockets', 150, 192), ('I2C + OLED', 40, 222), ('Built-ins: LED, buzzer, button, knob, light, temp', 300, 192),
                                  ('Motor: DRV8833 module, DIP (ON = AUTO), IN1-IN4, M1A-M2B', 300, 30)])
sch = (f'(kicad_sch (version 20231120) (generator "altrobyte_gen") (generator_version "8.0") (uuid "{root_uuid}") (paper "A2")\n'
       f'(title_block (title "Altrobyte IoT Box: ESP32 brain board") (date "2026-11-29") (rev "v2") (company "Altrobyte Lab"))\n'
       f'(lib_symbols {" ".join(libsyms)})\n{titles}\n' + '\n'.join(sch_items) +
       f'\n(sheet_instances (path "/" (page "1"))))\n')
with open(os.path.join(HERE, 'iotbox.kicad_sch'), 'w', encoding='utf-8') as f:
    f.write(sch)

# ======================================================================================================================
# 4. the PCB
# ======================================================================================================================
mm = pcbnew.FromMM
board = pcbnew.CreateEmptyBoard()
nets = {}


def net(name):
    if name not in nets:
        n = pcbnew.NETINFO_ITEM(board, name); board.Add(n); nets[name] = n
    return nets[name]


def load_fp(spec):
    lib, name = spec.split(':')
    path = LIB if lib == 'Altrobyte' else os.path.join(FPS, lib + '.pretty')
    fp = pcbnew.FootprintLoad(path, name)
    if fp is None:
        raise SystemExit('footprint not found: ' + spec)
    return fp


def flip(fp):
    pos = fp.GetPosition()
    try:
        fp.Flip(pos, pcbnew.FLIP_DIRECTION_TOP_BOTTOM)
    except Exception:
        fp.Flip(pos, False)


for p in parts:
    fp = load_fp(p['fp'])
    fp.SetReference(p['ref']); fp.SetValue(p['val'])
    board.Add(fp)
    fp.SetPosition(pcbnew.VECTOR2I(0, 0)); fp.SetOrientationDegrees(p['rot'])
    if p['center'] and len(fp.Pads()) > 0:     # put the middle of the pads where the plan says
        xs = [pd.GetPosition().x for pd in fp.Pads()]; ys = [pd.GetPosition().y for pd in fp.Pads()]
        cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    else:
        cx = cy = 0
    fp.SetPosition(pcbnew.VECTOR2I(int(mm(X0 + p['x']) - cx), int(mm(Y0 + p['y']) - cy)))
    if p['side'] == 'B':
        c = pcbnew.VECTOR2I(mm(X0 + p['x']), mm(Y0 + p['y']))
        fp.SetPosition(c)
        flip(fp)
    # pad nets from the same pin map the schematic used
    pinmap = {}
    for q in p.get('_pins', []):
        if q.get('net'):
            pinmap[q['num']] = q['net']
    for k, v in p['pins'].items():
        if k.isdigit():
            pinmap.setdefault(k, v)
    for pd in fp.Pads():
        n = pinmap.get(pd.GetNumber())
        if n:
            pd.SetNet(net(n))
            if p['ref'] == 'U3' and n == 'GND':      # the driver's ground pins: solid to the plane (heat)
                pd.SetLocalZoneConnection(pcbnew.ZONE_CONNECTION_FULL)
    # top side: hide the reference (the silkscreen carries the labels); bottom keeps it for assembly
    fp.Reference().SetVisible(p['side'] == 'B')

# outline: 150 x 190, 6 mm corners
R = 6.0
edge = pcbnew.Edge_Cuts


def seg(a, b):
    s = pcbnew.PCB_SHAPE(board); s.SetShape(pcbnew.SHAPE_T_SEGMENT); s.SetLayer(edge); s.SetWidth(mm(0.1))
    s.SetStart(pcbnew.VECTOR2I(mm(a[0]), mm(a[1]))); s.SetEnd(pcbnew.VECTOR2I(mm(b[0]), mm(b[1]))); board.Add(s)


def arc(cx, cy, a0):
    s = pcbnew.PCB_SHAPE(board); s.SetShape(pcbnew.SHAPE_T_ARC); s.SetLayer(edge); s.SetWidth(mm(0.1))
    pt = lambda a: pcbnew.VECTOR2I(mm(cx + R * math.cos(math.radians(a))), mm(cy + R * math.sin(math.radians(a))))
    s.SetArcGeometry(pt(a0), pt(a0 + 45), pt(a0 + 90)); board.Add(s)


x1, y1, x2, y2 = X0 - W / 2, Y0 - D / 2, X0 + W / 2, Y0 + D / 2
seg((x1 + R, y1), (x2 - R, y1)); seg((x2, y1 + R), (x2, y2 - R)); seg((x2 - R, y2), (x1 + R, y2)); seg((x1, y2 - R), (x1, y1 + R))
arc(x2 - R, y1 + R, 270); arc(x2 - R, y2 - R, 0); arc(x1 + R, y2 - R, 90); arc(x1 + R, y1 + R, 180)

# silkscreen: the blocks, names and the rule
F_SILK = pcbnew.F_SilkS


def stext(t, x, y, size=1.6, layer=F_SILK, bold=True):
    tx = pcbnew.PCB_TEXT(board); tx.SetText(t); tx.SetLayer(layer)
    tx.SetPosition(pcbnew.VECTOR2I(mm(X0 + x), mm(Y0 + y)))
    tx.SetTextSize(pcbnew.VECTOR2I(mm(size), mm(size))); tx.SetTextThickness(mm(size * (0.18 if bold else 0.12)))
    if layer == pcbnew.B_SilkS:
        tx.SetMirrored(True)
    board.Add(tx)


def sframe(xa, ya, xb, yb):
    s = pcbnew.PCB_SHAPE(board); s.SetShape(pcbnew.SHAPE_T_RECT); s.SetLayer(F_SILK); s.SetWidth(mm(0.3))
    s.SetStart(pcbnew.VECTOR2I(mm(X0 + xa), mm(Y0 + ya))); s.SetEnd(pcbnew.VECTOR2I(mm(X0 + xb), mm(Y0 + yb))); board.Add(s)


for i, x in enumerate(PX):
    stext(f'P{i + 1}', x, 92, 2.6); stext(f'P{i + 5}', x, -92, 2.6)
    stext(f'GPIO{GPIO[i]}', x + 9.5, 92, 1.2, bold=False); stext(f'GPIO{GPIO[i + 4]}', x + 9.5, -92, 1.2, bold=False)
stext('SENSORS  P1-P4', 0, 69.5, 1.5); stext('OUTPUTS  P5-P8', 0, -69.5, 1.5)
stext('I2C', 62, -8, 2.2)
sframe(-74, -2, -13, 64); stext('BUILT-IN', -61, 1.8, 2.0)
for n, x, y in [('LED', -63.5, 25.5), ('BUZZER', -43.5, 25.5), ('BUTTON', -23.5, 25.5), ('KNOB', -63.5, 55.5), ('LIGHT', -43.5, 55.5), ('TEMP', -23.5, 55.5)]:
    stext(n, x, y, 1.8)
sframe(-8, -2, 49, 64); stext('PATCH', 20, 1.8, 2.0)
for i, (x, y) in enumerate(PATCH_P):
    stext(f'P{i + 1}', x, y + 5, 1.6)
stext('GND', -1, 58.5, 1.5); stext('GND', 13, 58.5, 1.5); stext('5V ONLY', 33, 60.5, 1.6)
sframe(52, -2, 74, 70); stext('MOTOR', 63, 1.8, 1.8)
for k in range(4):
    stext(f'IN{k + 1}', 57, 14.5 + k * 13, 1.2); stext(['M1A', 'M1B', 'M2A', 'M2B'][k], 68, 16.5 + k * 14, 1.2)
stext('MOTOR LEADS', 58, 68.5, 1.0)
stext('Outer row: jumper wires, 3.3V MAX', -30, -21.8, 1.1)
stext('ON/OFF', -44, -12.5, 1.2)
for i, n in enumerate(['GND', '5V', '3V3']):
    stext(n, -38 + i * 9, -16, 1.2)
stext('DRIVER', 2.64, -7.3, 1.0); stext('DIP: ON = AUTO', 25, -10.5, 1.2); stext('MOTOR PWR', 40, -14, 1.2)
stext('ALTROBYTE  IoT BOX  v2', -33, -5, 1.9)
stext('Thick socket = power   Thin socket = signal', 20, -5, 1.2)
stext('ALTROBYTE IoT BOX v2  2026-11  altrobytelab.com', 0, 63, 1.8, pcbnew.B_SilkS)

# GND planes on both sides
for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
    z = pcbnew.ZONE(board); z.SetLayer(layer); z.SetNet(net('GND'))
    o = z.Outline(); o.NewOutline()
    for (ax, ay) in [(x1 + 0.5, y1 + 0.5), (x2 - 0.5, y1 + 0.5), (x2 - 0.5, y2 - 0.5), (x1 + 0.5, y2 - 0.5)]:
        o.Append(mm(ax), mm(ay))
    z.SetLocalClearance(mm(0.3)); z.SetMinThickness(mm(0.25))
    try:
        z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)   # drop copper islands that connect to nothing
    except Exception:
        pass
    try:
        z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
    except Exception:
        pass
    board.Add(z)

ds = board.GetDesignSettings()
ds.SetBoardThickness(mm(1.6))
pcbnew.ZONE_FILLER(board).Fill(board.Zones())
out = os.path.join(HERE, 'iotbox.kicad_pcb')
board.Save(out)
STACKUP = """(stackup
      (layer "F.SilkS" (type "Top Silk Screen") (color "White"))
      (layer "F.Paste" (type "Top Solder Paste"))
      (layer "F.Mask" (type "Top Solder Mask") (color "Black") (thickness 0.01))
      (layer "F.Cu" (type "copper") (thickness 0.035))
      (layer "dielectric 1" (type "core") (thickness 1.51) (material "FR4") (epsilon_r 4.5) (loss_tangent 0.02))
      (layer "B.Cu" (type "copper") (thickness 0.035))
      (layer "B.Mask" (type "Bottom Solder Mask") (color "Black") (thickness 0.01))
      (layer "B.Paste" (type "Bottom Solder Paste"))
      (layer "B.SilkS" (type "Bottom Silk Screen") (color "White"))
      (copper_finish "ENIG")
      (dielectric_constraints no)
    )"""
txt = open(out, encoding='utf-8').read()
if '(stackup' not in txt:
    txt = txt.replace('(setup', '(setup\n    ' + STACKUP, 1)
    open(out, 'w', encoding='utf-8').write(txt)

# project files so ${KIPRJMOD} and the Altrobyte library resolve
with open(os.path.join(HERE, 'iotbox.kicad_pro'), 'w') as f:
    json.dump({'meta': {'filename': 'iotbox.kicad_pro', 'version': 1}}, f)
with open(os.path.join(HERE, 'fp-lib-table'), 'w') as f:
    f.write('(fp_lib_table (version 7)\n  (lib (name "Altrobyte")(type "KiCad")(uri "${KIPRJMOD}/Altrobyte.pretty")(options "")(descr "Altrobyte custom footprints"))\n)\n')

used = sorted({n for n in nets})
print('parts', len(parts), 'nets', len(used))
print('saved', out)

