// Robot controller (2 Dec 2026, founder): drives the leg/wheel transforming robot over Bluetooth. The board runs the
// PlatformIO project "servotest" (ESP32, BLE name "Altrobyte-Bot", Nordic UART). One command per write:
//   L leg mode · W wheel mode · F/B forward/back · LT/RT turn · S stop · V<10..90> speed · D demo · ? status
// A drive button repeats its command every 250 ms while held and sends S when let go; the board stops by itself after
// 700 ms without one, so a dropped link never leaves it running.
//
// 25 Dec 2026 (founder: "unpredictable actions"), for robot firmware v2: the robot says STATE MOVING / READY, so the
// buttons are off while it moves (a tap there used to run later by surprise); STOP is sent with a write that waits for
// the robot's acknowledgement, three times; the robot's own numbers are shown (calibration, speed), never the app's
// guess; a restart and its reason (BROWNOUT = weak supply) are shown in plain words; wheel stop/trim calibration.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:universal_ble/universal_ble.dart';

const _svc = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
const _rx = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
const _tx = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';
const _ink = Color(0xFF0E1726);
const _orange = Color(0xFFFF6A1A);

class RobotControlScreen extends StatefulWidget {
  const RobotControlScreen({super.key});
  @override
  State<RobotControlScreen> createState() => _RobotControlScreenState();
}

class _RobotControlScreenState extends State<RobotControlScreen> {
  final _found = <String, BleDevice>{};
  StreamSubscription? _scanSub, _linkSub, _notifySub;
  Timer? _scanStop, _hold, _resync;
  bool _scanning = false, _connecting = false;
  BleDevice? _bot;
  String _mode = '?', _last = 'Not connected';
  bool _busy = false;        // the robot said STATE MOVING: no new moves until READY
  bool _lowPower = false;    // the robot restarted from a brownout and moves gently
  String? _resetWhy;         // POWERON / BROWNOUT / ...
  double _speed = 20;        // a calm start (2 Dec 2026: 40 was too fast)
  BleDevice? _lastBot;       // to join again when the robot restarts
  int _retries = 0;
  List<int>? _cal;           // leg angles: LEG left, LEG right, WHEEL left, WHEEL right (from the robot's CAL line)
  List<int>? _wcal;          // wheel stop L, stop R, trim L, trim R (from WCAL)
  String? _problem;

  @override
  void dispose() {
    _hold?.cancel();
    _resync?.cancel();
    _scanStop?.cancel();
    _scanSub?.cancel();
    _linkSub?.cancel();
    _notifySub?.cancel();
    final b = _bot;
    if (b != null) {
      UniversalBle.write(b.deviceId, _svc, _rx, utf8.encode('S'), withoutResponse: false).catchError((_) {});
      UniversalBle.disconnect(b.deviceId).catchError((_) {});
    }
    UniversalBle.stopScan().catchError((_) {});
    super.dispose();
  }

  Future<bool> _ready() async {
    try {
      if (!await UniversalBle.hasPermissions()) await UniversalBle.requestPermissions();
      if (!await UniversalBle.hasPermissions()) {
        setState(() => _problem = 'Allow "Nearby devices" (Bluetooth) for this app, then tap Find robot again.');
        return false;
      }
      var state = await UniversalBle.getBluetoothAvailabilityState();
      if (state == AvailabilityState.poweredOff) {
        await UniversalBle.enableBluetooth().catchError((_) => false);
        state = await UniversalBle.getBluetoothAvailabilityState();
      }
      if (state != AvailabilityState.poweredOn) {
        setState(() => _problem = 'Turn Bluetooth on, then tap Find robot again.');
        return false;
      }
      setState(() => _problem = null);
      return true;
    } catch (_) {
      setState(() => _problem = 'Bluetooth is not available on this phone.');
      return false;
    }
  }

  Future<void> _scan() async {
    if (_scanning || !await _ready()) return;
    _found.clear();
    setState(() => _scanning = true);
    _scanSub?.cancel();
    _scanSub = UniversalBle.scanStream.listen((d) {
      final name = d.name ?? '';
      final ours = name.toLowerCase().contains('altrobyte') || d.services.any((s) => s.toLowerCase() == _svc);
      if (ours && mounted) setState(() => _found[d.deviceId] = d);
    });
    try {
      await UniversalBle.startScan();
    } catch (_) {
      setState(() { _scanning = false; _problem = 'Could not scan. Turn Bluetooth and location on, then try again.'; });
      return;
    }
    _scanStop = Timer(const Duration(seconds: 8), _stopScan);
  }

  Future<void> _stopScan() async {
    _scanStop?.cancel();
    try { await UniversalBle.stopScan(); } catch (_) {}
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _connect(BleDevice d) async {
    await _stopScan();
    setState(() { _connecting = true; _problem = null; });
    try {
      await UniversalBle.connect(d.deviceId, timeout: const Duration(seconds: 15));
      await UniversalBle.discoverServices(d.deviceId);
      await _notifySub?.cancel();          // one listener only: a second one showed every message twice
      _notifySub = UniversalBle.characteristicValueStream(d.deviceId, _tx).listen(_heard);
      await UniversalBle.subscribeNotifications(d.deviceId, _svc, _tx);
      await _linkSub?.cancel();
      _linkSub = UniversalBle.connectionStream(d.deviceId).listen((on) {
        if (on || !mounted) return;
        _hold?.cancel(); _hold = null;
        setState(() { _bot = null; _mode = '?'; _busy = false; _last = 'Robot disconnected. Joining again…'; });
        _rejoin();
      });
      _retries = 0;
      _lastBot = d;
      setState(() { _bot = d; _busy = false; _last = 'Connected'; });
      await _send('V${_speed.round()}');
      await _send('?');
      await _send('C?');
      await _send('W?');
    } catch (_) {
      UniversalBle.disconnect(d.deviceId).catchError((_) {});
      setState(() => _problem = 'Could not connect. Keep the robot close and switched on, then try again.');
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  /// The robot restarts when its supply dips (brownout); it advertises again in about two seconds, so join it again
  /// a few times before giving up.
  Future<void> _rejoin() async {
    final d = _lastBot;
    if (d == null || _retries >= 5 || !mounted) {
      if (mounted) setState(() => _last = 'Robot disconnected. Tap Find robot. If it keeps happening, give the servos their own 5 V supply.');
      return;
    }
    _retries++;
    await Future.delayed(const Duration(seconds: 3));
    if (!mounted || _bot != null) return;
    await _connect(d);
    if (_bot == null) _rejoin();
  }

  /// One line from the robot. Plain words for the learner; the robot's own state decides what the buttons allow.
  void _heard(List<int> v) {
    final t = utf8.decode(v, allowMalformed: true).trim();
    if (!mounted || t.isEmpty) return;
    setState(() {
      final st = RegExp(r'^STATUS (\w+)(?: (READY|MOVING))?(.*)$').firstMatch(t);
      final cal = RegExp(r'^CAL (\d+) (\d+) (\d+) (\d+)').firstMatch(t);
      final wcal = RegExp(r'^WCAL stop (\d+) (\d+) trim (\d+) (\d+)').firstMatch(t);
      final sp = RegExp(r'^SPEED (\d+)').firstMatch(t);
      if (st != null) {
        _mode = st.group(1)!;
        if (st.group(2) != null) _busy = st.group(2) == 'MOVING';
        final rest = st.group(3) ?? '';
        _lowPower = rest.contains('LOWPOWER');
        _resetWhy = RegExp(r'reset (\w+)').firstMatch(rest)?.group(1) ?? _resetWhy;
        _last = _busy ? 'Moving…' : 'Ready';
      } else if (t == 'STATE MOVING') {
        _busy = true; _last = 'Moving… (STOP works any time)';
      } else if (t == 'STATE READY') {
        _busy = false;
        if (_last.startsWith('Moving')) _last = 'Ready';
      } else if (t.startsWith('MODE ')) {
        _mode = t.substring(5); _last = _mode == 'WHEEL' ? 'Wheels ready. Hold an arrow to drive.' : 'Standing on its legs.';
      } else if (t.startsWith('BUSY')) {
        _last = 'Wait, the robot is still moving.';
      } else if (t.startsWith('STOP')) {
        _last = t.contains('demo') ? 'Stopped. Demo ended.' : 'Stopped.';
      } else if (cal != null) {
        _cal = [for (var i = 1; i <= 4; i++) int.parse(cal.group(i)!)];
      } else if (wcal != null) {
        _wcal = [for (var i = 1; i <= 4; i++) int.parse(wcal.group(i)!)];
      } else if (sp != null) {
        _speed = int.parse(sp.group(1)!).toDouble().clamp(10, 60);
        _last = t.contains('limited') ? 'Speed limited to 30: the battery is weak.' : 'Speed ${sp.group(1)}';
      } else if (t.startsWith('ERR switch')) {
        _last = 'Switch to Wheels first.';
      } else if (t.startsWith('DRIVE ') || t == 'SAVED' || t.startsWith('WHEEL STOP TEST') || t.startsWith('DEMO') || t.startsWith('CENTRE')) {
        _last = t == 'SAVED' ? 'Saved on the robot.' : t.startsWith('WHEEL STOP TEST') ? 'Testing the stop point: the wheel should not move. Tap STOP to end.' : t;
      }
    });
  }

  Future<void> _send(String cmd) async {
    final b = _bot;
    if (b == null) return;
    try {
      await UniversalBle.write(b.deviceId, _svc, _rx, utf8.encode(cmd), withoutResponse: true);
    } catch (_) {
      if (mounted) setState(() => _last = 'Could not reach the robot. Keep the phone close.');
    }
  }

  /// STOP must arrive: a write the robot acknowledges, sent three times (a lost packet never leaves it moving).
  Future<void> _stop() async {
    final b = _bot;
    if (b == null) return;
    for (var i = 0; i < 3; i++) {
      try {
        await UniversalBle.write(b.deviceId, _svc, _rx, utf8.encode('S'), withoutResponse: false);
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 80));
    }
  }

  /// A move was asked: buttons off at once. If the robot's STATE MOVING / READY does not come (a lost packet, or it
  /// answered BUSY), ask its status after 3 s so the buttons never stay locked on a guess.
  void _expectMove(String cmd, String text) {
    setState(() { _busy = true; _last = text; });
    _send(cmd);
    _resync?.cancel();
    _resync = Timer(const Duration(seconds: 3), () => _send('?'));
  }

  void _press(String cmd) {
    HapticFeedback.selectionClick();
    _hold?.cancel();
    _send(cmd);
    _hold = Timer.periodic(const Duration(milliseconds: 250), (_) => _send(cmd));
  }

  void _release() {
    if (_hold == null) return;
    _hold?.cancel();
    _hold = null;
    _stop();
  }

  Widget _driveButton(IconData icon, String cmd, String label) {
    final on = _bot != null && _mode == 'WHEEL' && !_busy;
    return Listener(
      onPointerDown: on ? (_) => _press(cmd) : null,
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: Container(
        width: 84, height: 84,
        decoration: BoxDecoration(color: on ? _orange : Colors.white12, borderRadius: BorderRadius.circular(22)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: on ? Colors.white : Colors.white38, size: 34),
          Text(label, style: TextStyle(color: on ? Colors.white : Colors.white38, fontSize: 11, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  Widget _modeButton(String label, String cmd, IconData icon, bool active) => Expanded(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: active ? _orange : const Color(0xFF1B2A44), padding: const EdgeInsets.symmetric(vertical: 16),
              disabledBackgroundColor: active ? _orange.withValues(alpha: 0.5) : Colors.white10,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: _bot == null || _busy || active ? null : () {
            HapticFeedback.mediumImpact();
            _expectMove(cmd, 'Moving… (STOP works any time)');
          },
          icon: Icon(icon),
          label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      );

  String get _modeText => switch (_mode) {
        'LEG' => 'Legs',
        'WHEEL' => 'Wheels',
        'MID' => 'Mid-way',
        'UNKNOWN' => 'Not set yet',
        _ => '…',
      };

  @override
  Widget build(BuildContext context) {
    final b = _bot;
    return Scaffold(
      backgroundColor: _ink,
      appBar: AppBar(
        backgroundColor: _ink,
        foregroundColor: Colors.white,
        title: const Text('Robot controller'),
        actions: [
          if (b != null)
            TextButton(onPressed: () { _lastBot = null; _linkSub?.cancel(); _notifySub?.cancel(); _stop(); UniversalBle.disconnect(b.deviceId).catchError((_) {}); setState(() { _bot = null; _busy = false; _last = 'Disconnected'; }); },
                child: const Text('Disconnect', style: TextStyle(color: Colors.white70))),
        ],
      ),
      body: SafeArea(
        child: b == null ? _finder() : ListView(padding: const EdgeInsets.all(18), children: [
          Row(children: [
            const Icon(Icons.bluetooth_connected, color: Color(0xFF3DDC84)),
            const SizedBox(width: 8),
            Expanded(child: Text(b.name ?? 'Altrobyte-Bot', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
            Text('Mode: $_modeText', style: const TextStyle(color: Colors.white70)),
          ]),
          const SizedBox(height: 6),
          Text(_last, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(color: _orange, backgroundColor: Colors.white10)),
          if (_resetWhy == 'BROWNOUT' || _lowPower)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFF4A2A10), borderRadius: BorderRadius.circular(12)),
              child: const Text('The robot restarted because the battery voltage dropped. It now moves gently (speed max 30). '
                  'Use fresh cells, and fit a 470–1000 µF capacitor across the servo supply.',
                  style: TextStyle(color: Color(0xFFFFD2B0), fontSize: 12.5)),
            ),
          const SizedBox(height: 18),
          Row(children: [
            _modeButton('Legs', 'L', Icons.accessibility_new, _mode == 'LEG'),
            const SizedBox(width: 12),
            _modeButton('Wheels', 'W', Icons.directions_car_filled, _mode == 'WHEEL'),
          ]),
          if (_mode != 'WHEEL' && !_busy)
            Padding(padding: const EdgeInsets.only(top: 10), child: Text(
                _mode == 'MID' || _mode == 'UNKNOWN' ? 'Tap Legs or Wheels to set the pose.' : 'Switch to Wheels to drive.',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60))),
          const SizedBox(height: 22),
          Center(child: _driveButton(Icons.keyboard_arrow_up, 'F', 'Forward')),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _driveButton(Icons.rotate_left, 'LT', 'Left'),
            const SizedBox(width: 12),
            GestureDetector(
              onTap: () { HapticFeedback.heavyImpact(); _hold?.cancel(); _hold = null; _stop(); },
              child: Container(width: 84, height: 84, decoration: BoxDecoration(color: const Color(0xFFD32F2F), borderRadius: BorderRadius.circular(42)),
                  child: const Center(child: Text('STOP', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)))),
            ),
            const SizedBox(width: 12),
            _driveButton(Icons.rotate_right, 'RT', 'Right'),
          ]),
          const SizedBox(height: 12),
          Center(child: _driveButton(Icons.keyboard_arrow_down, 'B', 'Back')),
          const SizedBox(height: 24),
          Text('Speed ${_speed.round()}', style: const TextStyle(color: Colors.white)),
          Slider(
            value: _speed, min: 10, max: 60, divisions: 10, activeColor: _orange,
            onChanged: (v) => setState(() => _speed = v),
            onChangeEnd: (v) => _send('V${v.round()}'),
          ),
          const SizedBox(height: 8),
          _calibration(),
          _wheelCalibration(),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white24), padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: _busy ? null : () => _expectMove('D', 'Demo running… (STOP ends it)'),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Run the demo (legs → wheels → drive → turn → legs)'),
          ),
        ]),
      ),
    );
  }

  Widget _stepper(String name, int value, String unit, VoidCallback? minus, VoidCallback? plus) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(name, style: const TextStyle(color: Colors.white70))),
          IconButton(color: Colors.white, disabledColor: Colors.white24, icon: const Icon(Icons.remove_circle_outline), onPressed: minus),
          SizedBox(width: 52, child: Text('$value$unit', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          IconButton(color: Colors.white, disabledColor: Colors.white24, icon: const Icon(Icons.add_circle_outline), onPressed: plus),
        ]),
      );

  Widget _saveRow() => Row(children: [
        Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: _orange), onPressed: _busy ? null : () => _send('CSAVE'), child: const Text('Save on the robot'))),
        const SizedBox(width: 10),
        TextButton(onPressed: _busy ? null : () => _send('CRESET'), child: const Text('Reset', style: TextStyle(color: Colors.white70))),
      ]);

  /// Calibrate the legs (2 Dec 2026, founder: the legs crossed underneath coming back to LEG mode). Each − / + moves that
  /// leg 2° slowly so the pose is seen; the number shown is the robot's own (it answers with CAL). Save keeps it.
  Widget _calibration() {
    final c = _cal;
    const keys = ['DL', 'DR', 'UL', 'UR'];
    const names = ['Legs mode · left leg', 'Legs mode · right leg', 'Wheels mode · left leg', 'Wheels mode · right leg'];
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        collapsedIconColor: Colors.white70,
        iconColor: Colors.white70,
        tilePadding: EdgeInsets.zero,
        title: const Text('Calibrate the legs', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        subtitle: const Text('Stand it straight, then fold it so nothing touches. Save when it looks right.',
            style: TextStyle(color: Colors.white54, fontSize: 12)),
        children: [
          if (c == null)
            const Padding(padding: EdgeInsets.all(8), child: Text('Reading the robot…', style: TextStyle(color: Colors.white54)))
          else ...[
            for (var i = 0; i < 4; i++)
              _stepper(names[i], c[i], '°',
                  _busy ? null : () => _expectMove('C${keys[i]}${(c[i] - 2).clamp(0, 180)}', 'Moving the leg…'),
                  _busy ? null : () => _expectMove('C${keys[i]}${(c[i] + 2).clamp(0, 180)}', 'Moving the leg…')),
            _saveRow(),
          ],
        ],
      ),
    );
  }

  /// Wheel stop point (the wheel must stand still when it should stop) and speed trim (the robot drives straight).
  Widget _wheelCalibration() {
    final w = _wcal;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        collapsedIconColor: Colors.white70,
        iconColor: Colors.white70,
        tilePadding: EdgeInsets.zero,
        title: const Text('Calibrate the wheels', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        subtitle: const Text('Stop point: change it until the wheel stands still. Trim: lower the faster wheel if it curves.',
            style: TextStyle(color: Colors.white54, fontSize: 12)),
        children: [
          if (w == null)
            const Padding(padding: EdgeInsets.all(8), child: Text('Reading the robot…', style: TextStyle(color: Colors.white54)))
          else ...[
            _stepper('Left wheel · stop point', w[0], '',
                _busy || w[0] <= 80 ? null : () => _send('CSL${w[0] - 1}'), _busy || w[0] >= 100 ? null : () => _send('CSL${w[0] + 1}')),
            _stepper('Right wheel · stop point', w[1], '',
                _busy || w[1] <= 80 ? null : () => _send('CSR${w[1] - 1}'), _busy || w[1] >= 100 ? null : () => _send('CSR${w[1] + 1}')),
            _stepper('Left wheel · speed', w[2], '%',
                _busy || w[2] <= 50 ? null : () => _send('CTL${w[2] - 5}'), _busy || w[2] >= 150 ? null : () => _send('CTL${w[2] + 5}')),
            _stepper('Right wheel · speed', w[3], '%',
                _busy || w[3] <= 50 ? null : () => _send('CTR${w[3] - 5}'), _busy || w[3] >= 150 ? null : () => _send('CTR${w[3] + 5}')),
            const Padding(padding: EdgeInsets.only(bottom: 6), child: Text('A stop-point change runs both wheels on their stop signal: tap STOP to end the test.',
                style: TextStyle(color: Colors.white38, fontSize: 11.5))),
            _saveRow(),
          ],
        ],
      ),
    );
  }

  Widget _finder() => ListView(padding: const EdgeInsets.all(18), children: [
        const Text('Switch the robot on, keep it close, and find it.', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _orange, padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: _scanning || _connecting ? null : _scan,
          icon: _scanning ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.bluetooth_searching),
          label: Text(_scanning ? 'Looking…' : 'Find robot'),
        ),
        if (_problem != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_problem!, style: const TextStyle(color: Color(0xFFFF8A80)))),
        const SizedBox(height: 10),
        for (final d in _found.values)
          Card(
            color: const Color(0xFF1B2A44),
            child: ListTile(
              leading: const Icon(Icons.smart_toy_outlined, color: Colors.white),
              title: Text(d.name ?? 'Robot', style: const TextStyle(color: Colors.white)),
              subtitle: Text('${d.rssi ?? ''} dBm', style: const TextStyle(color: Colors.white54)),
              trailing: _connecting ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Connect', style: TextStyle(color: _orange)),
              onTap: _connecting ? null : () => _connect(d),
            ),
          ),
        if (!_scanning && _found.isEmpty)
          const Padding(padding: EdgeInsets.only(top: 12), child: Text('No robot found yet. Its name is Altrobyte-Bot.', style: TextStyle(color: Colors.white38))),
      ]);
}
