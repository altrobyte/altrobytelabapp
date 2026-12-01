// Drawings of each lab kit, from simple shapes of its real parts (no product photos yet).
// Shared by /kits and the homepage, so a kit looks the same wherever it is shown (26 Nov 2026).
(function () {
  function R(x, y, w, h, c, rx) { return '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + h + '" rx="' + (rx || 0) + '" fill="' + c + '"/>'; }
  function T(x, y, s, c, t, f) { return '<text x="' + x + '" y="' + y + '" font-size="' + s + '" font-family="' + (f || 'Inter') + '" fill="' + c + '" text-anchor="middle">' + t + '</text>'; }
  function C(x, y, r, c, extra) { return '<circle cx="' + x + '" cy="' + y + '" r="' + r + '" fill="' + c + '"' + (extra || '') + '/>'; }
  function pcb(x, y, w, h, c) { var d = ''; for (var i = 0; i < Math.floor((w - 4) / 7); i++) d += R(x + 3 + i * 7, y + 1, 3, 3, '#d9b25a') + R(x + 3 + i * 7, y + h - 4, 3, 3, '#d9b25a'); return R(x, y, w, h, c, 3) + d; }
  function esp(x, y, label) { return pcb(x, y, 62, 30, '#1b2b4a') + R(x + 6, y + 7, 26, 16, '#c7ced8', 2) + R(x + 50, y + 11, 10, 8, '#9aa4b2') + T(x + 19, y + 18, 5.5, '#34445c', label || 'ESP32'); }
  function bb(x, y, w) { var d = ''; for (var i = 0; i < Math.floor((w - 8) / 6); i++) for (var j = 0; j < 4; j++) d += C(x + 6 + i * 6, y + 8 + j * 6 + (j > 1 ? 6 : 0), 1.1, '#9aa6b4'); return R(x, y, w, 40, '#eef1f4', 3) + d; }
  function dht(x, y) { return pcb(x, y, 30, 22, '#1f4fa0') + R(x + 7, y + 3, 16, 16, '#f2f4f7', 2) + R(x + 9, y + 7, 12, 1, '#b8c0cc') + R(x + 9, y + 11, 12, 1, '#b8c0cc') + R(x + 9, y + 15, 12, 1, '#b8c0cc'); }
  function sonar(x, y) { return pcb(x, y, 32, 20, '#1f4fa0') + C(x + 8, y + 10, 7, '#c7ced8', ' stroke="#7d8796"') + C(x + 24, y + 10, 7, '#c7ced8', ' stroke="#7d8796"'); }
  function pir(x, y) { return pcb(x, y, 26, 26, '#14532d') + C(x + 13, y + 13, 9, '#f8fafc', ' opacity=".92"'); }
  function oled(x, y) { return pcb(x, y, 34, 30, '#0d1726') + R(x + 3, y + 5, 28, 18, '#03070d') + R(x + 6, y + 9, 16, 2, '#38E1D3') + R(x + 6, y + 14, 22, 2, '#38E1D3') + R(x + 6, y + 19, 10, 2, '#38E1D3'); }
  function relay(x, y) { return pcb(x, y, 40, 26, '#14532d') + R(x + 4, y + 4, 15, 18, '#2563eb', 1) + R(x + 21, y + 4, 15, 18, '#2563eb', 1); }
  function servo(x, y) { return R(x, y, 30, 18, '#2f6fd6', 2) + C(x + 9, y - 2, 5, '#f3f4f6') + R(x + 5, y - 4, 20, 4, '#f3f4f6', 2); }
  function ring(x, y) { var d = ''; for (var i = 0; i < 12; i++) { var a = i / 12 * Math.PI * 2; d += C((x + Math.cos(a) * 12).toFixed(1), (y + Math.sin(a) * 12).toFixed(1), 2.4, 'hsl(' + (i * 30) + ',90%,60%)'); } return C(x, y, 16, '#111827') + d; }
  function dmm(x, y) { return R(x, y, 30, 48, '#f5b301', 5) + R(x + 4, y + 5, 22, 12, '#c9d6c2', 1) + T(x + 15, y + 14, 7, '#222', '3.30', 'monospace') + C(x + 15, y + 31, 8, '#333') + R(x + 14, y + 24, 2, 7, '#ddd'); }
  function iron(x, y) { return R(x, y, 46, 7, '#d1453b', 3.5) + R(x + 46, y + 2, 16, 3, '#b8c0cc') + '<path d="M' + (x + 62) + ' ' + (y + 2) + 'l6 1.5-6 1.5z" fill="#8a94a3"/>'; }
  function car(x, y) { return R(x - 6, y - 4, 16, 12, '#1f2937', 3) + R(x + 76, y - 4, 16, 12, '#1f2937', 3) + R(x - 6, y + 26, 16, 12, '#1f2937', 3) + R(x + 76, y + 26, 16, 12, '#1f2937', 3) + R(x, y, 86, 34, '#f2c94c', 6); }
  function cam(x, y) { return pcb(x, y, 26, 34, '#111827') + C(x + 13, y + 14, 7, '#1f2937', ' stroke="#6b7280" stroke-width="2"') + C(x + 13, y + 14, 3, '#38E1D3'); }
  function mic(x, y) { return pcb(x, y, 22, 22, '#6d28d9') + C(x + 11, y + 11, 5, '#d1d5db'); }
  function spk(x, y) { return C(x, y, 16, '#1f2937') + C(x, y, 10, '#374151') + C(x, y, 4, '#6b7280'); }
  function tft(x, y) { return pcb(x, y, 64, 46, '#b91c1c') + R(x + 4, y + 5, 56, 36, '#0b1220') + R(x + 8, y + 10, 22, 12, '#FF6A1A', 2) + R(x + 34, y + 10, 22, 12, '#38E1D3', 2) + R(x + 8, y + 26, 48, 10, '#22344F', 2); }
  function nucleo(x, y) { return R(x, y, 58, 44, '#f3f4f6', 3) + R(x + 3, y + 3, 52, 12, '#2d6a4f') + R(x + 20, y + 21, 18, 18, '#1f2937') + T(x + 29, y + 12, 6, '#fff', 'STM32'); }
  function meter(x, y) { return R(x, y, 40, 56, '#e5e7eb', 3) + R(x + 5, y + 8, 30, 13, '#0f2f2c') + T(x + 20, y + 18, 7, '#38E1D3', '230.1', 'monospace') + R(x + 5, y + 44, 5, 8, '#6b7280') + R(x + 13, y + 44, 5, 8, '#6b7280') + R(x + 21, y + 44, 5, 8, '#6b7280') + R(x + 29, y + 44, 5, 8, '#6b7280'); }
  function psu(x, y) { var d = ''; for (var i = 0; i < 5; i++) d += R(x + 4, y + 18 + i * 6, 26, 2, '#6b7280'); return R(x, y, 34, 56, '#9ca3af', 2) + d + T(x + 17, y + 11, 7, '#111', '24V'); }
  function estop(x, y) { return R(x - 16, y - 16, 32, 32, '#facc15', 3) + C(x, y, 11, '#dc2626'); }
  function prox(x, y) { return R(x, y + 8, 18, 38, '#9ca3af', 8) + R(x, y, 18, 10, '#4b5563'); }
  function rpi(x, y) { return R(x, y, 70, 46, '#15803d', 4) + R(x + 24, y + 14, 18, 18, '#cbd5e1') + R(x + 58, y + 4, 14, 10, '#9ca3af') + R(x + 58, y + 18, 14, 10, '#9ca3af') + R(x + 58, y + 32, 14, 10, '#9ca3af') + T(x + 14, y + 40, 6, '#fff', 'Pi 5'); }
  function plant(x, y) { return '<path d="M' + x + ' ' + y + 'c-10-14-4-26 0-30c4 4 10 16 0 30z" fill="#16a34a"/>' + R(x - 9, y, 18, 20, '#a16207', 3); }
  var ART = {
    starter: function () { return bb(14, 96, 124) + esp(34, 70) + dht(150, 28) + sonar(148, 66) + pir(106, 26) + oled(196, 24) + relay(192, 68) + servo(246, 38) + ring(266, 76) + dmm(276, 104) + iron(150, 132); },
    robot: function () { return car(70, 74) + esp(82, 76) + sonar(150, 32) + nucleo(190, 20) + servo(236, 42) + oled(30, 22) + ring(282, 76) + dmm(274, 102) + iron(150, 138); },
    iot: function () { return bb(14, 98, 110) + esp(24, 72) + esp(96, 30) + dht(166, 24) + oled(204, 22) + relay(246, 24) + pir(166, 62) + ring(220, 88) + plant(260, 118) + dmm(286, 100) + iron(130, 140); },
    ai: function () { return esp(20, 28, 'ESP32-S3') + mic(96, 32) + spk(146, 44) + nucleo(170, 74) + tft(214, 20) + ring(56, 108) + oled(92, 92) + pir(140, 94) + dmm(282, 100) + iron(176, 134); },
    ind: function () { return R(8, 22, 304, 6, '#6b7280', 2) + psu(14, 32) + meter(54, 32) + nucleo(102, 30) + relay(168, 34) + estop(236, 50) + prox(266, 32) + prox(290, 32) + esp(20, 108) + oled(92, 106) + dmm(140, 100) + iron(184, 132); },
    iron: function () { return rpi(14, 20) + nucleo(96, 20) + esp(164, 26, 'ESP32-S3') + tft(240, 18) + car(30, 104) + spk(160, 120) + meter(196, 94) + estop(262, 118) + ring(296, 84); }
  };
  window.KitArt = { R: R, ART: ART };
})();
