// Altrobyte IoT Box: the files to make (28 Nov 2026). Same layout as the 3D viewer
// (https://claude.ai/artifact/HZUgSNVjfyb5PqnTVoWJJn). Units mm. Drawing: y up = back of the box, so front is -y.
//   openscad -o iotbox-frame.stl       -D 'PART="frame"' iotbox.scad    3D print, PLA/PETG, 0.2 mm, 3 walls, 20 %
//   openscad -o iotbox-plate.dxf       -D 'PART="plate"' iotbox.scad    laser cut, 3 mm acrylic
//   openscad -o iotbox-pcb-outline.dxf -D 'PART="pcb"'   iotbox.scad    board outline + hole/part positions for the PCB layout
// Marked "CHECK" = taken from standard sizes, measure the real part before cutting.
PART = "frame";
$fn = 48;

W = 150; D = 190;          // box outside
WALL = 2.5; H = 30;        // frame
R = 8;                     // corner radius
SCREW = [W / 2 - 8, D / 2 - 8];   // M3 screws through PCB and plate into the frame's corner posts
POST = 9;                  // corner post diameter
INSERT = 4.0;              // hole for an M3 heat-set insert (or 2.6 for self-tapping M3)

module rr(w, d, r) offset(r) square([w - 2 * r, d - 2 * r], center = true);

// ---- frame: one piece, posts in the corners, a slot on the right for the motor leads ----
module frame() {
    difference() {
        union() {
            linear_extrude(H) difference() { rr(W, D, R); rr(W - 2 * WALL, D - 2 * WALL, R - WALL); }
            // corner posts, joined to the corner so they do not snap; kept inside the outline
            intersection() {
                linear_extrude(H) rr(W, D, R);
                for (sx = [-1, 1], sy = [-1, 1]) translate([sx * SCREW[0], sy * SCREW[1], 0])
                    hull() { cylinder(d = POST, h = H); translate([sx * 6, sy * 6, 0]) cylinder(d = POST, h = H); }
            }
        }
        for (sx = [-1, 1], sy = [-1, 1]) translate([sx * SCREW[0], sy * SCREW[1], -1]) cylinder(d = INSERT, h = H + 2);
        // motor lead grommet: right wall, 16 x 6 mm, behind the drive wheels
        translate([W / 2 - WALL - 1, -25 - 8, H - 12]) cube([WALL + 2, 16, 6]);
        // USB cable notch is not needed: the DevKit's USB is on top of the PCB
    }
}

// ---- bottom plate: corner screws, wheel and caster bolt holes, battery holder, feet ----
module plate() {
    difference() {
        rr(W, D, R);
        for (sx = [-1, 1], sy = [-1, 1]) translate([sx * SCREW[0], sy * SCREW[1]]) circle(d = 3.4);
        // TT motor brackets, left and right (CHECK: match your bracket's holes)
        for (sx = [-1, 1], y = [-12, -38]) translate([sx * 61, y]) circle(d = 3.4);
        // caster at the back (CHECK: match your caster's plate)
        for (x = [-12, 12], y = [70, 54]) translate([x, y]) circle(d = 3.4);
        // 4 x AA holder (CHECK)
        for (x = [-20, 20]) translate([x, -30]) circle(d = 3.4);
        // motor lead hole up into the box
        translate([45, -25]) circle(d = 10);
    }
}

// ---- PCB outline with every hole and the parts' places (for the PCB designer) ----
// front of the box is -y. Each mark: hole diameter for panel parts; small crosses = centres of other parts.
module mark(x, y, d) translate([x, y]) circle(d = d);
module cross(x, y, s = 3) translate([x, y]) { square([s, 0.3], center = true); square([0.3, s], center = true); }
module pcb() {
    difference() {
        rr(W, D, 6);
        for (sx = [-1, 1], sy = [-1, 1]) mark(sx * SCREW[0], sy * SCREW[1], 3.2);
        // GX12: P1-P4 front, P5-P8 back (3-pin), I2C (4-pin). CHECK: PCB-mount GX12 footprint from the seller
        for (x = [-50, -17, 17, 50]) { mark(x, -78, 12.2); mark(x, 78, 12.2); }
        mark(62, 20, 12.2);
        // 2 mm patch sockets (CHECK hole for your socket): built-ins, P1-P8, GND, IN1-IN4
        for (p = [[-55, -16], [-36, -16], [-17, -16], [-55, -46], [-36, -46], [-17, -46]]) mark(p[0], p[1], 2.5);
        for (x = [-1, 13, 27, 41]) { mark(x, -14, 2.5); mark(x, -34, 2.5); }
        for (x = [-1, 13]) mark(x, -53, 2.5);
        for (i = [0 : 3]) mark(57, -(10 + i * 13), 2.5);
        // 4 mm power sockets: 5V and M1A-M2B
        mark(33, -53, 4.5);
        for (i = [0 : 3]) mark(68, -(10 + i * 14), 4.5);
    }
    // where the other parts sit (crosses): DevKit, OLED, switch, DRV8833, DIP, built-in parts
    for (p = [[-38, 47], [22, 47], [-62, 20], [4, 18], [22, 18], [40, 18], [-51, 20],
              [-64, -16], [-45, -16], [-26, -16], [-64, -46], [-45, -46], [-26, -46]]) cross(p[0], p[1]);
}

if (PART == "frame") frame();
else if (PART == "plate") plate();
else if (PART == "pcb") pcb();
else { color("#2A2E35") frame(); color([0.95, 0.85, 0.6, 0.8]) translate([0, 0, -3]) linear_extrude(3) plate(); }
