// Robot controller (2 Dec 2026, founder): drives the leg/wheel transforming robot over Bluetooth. The board runs the
// PlatformIO project "servotest" (ESP32, BLE name "Altrobyte-Bot", Nordic UART). One command per write:
//   L leg mode · W wheel mode · F/B forward/back · LT/RT turn · S stop · V<10..90> speed · D demo · ? status
// A drive button repeats its command every 250 ms while held and sends S when let go; the board stops by itself after
// 700 ms without one, so a dropped link never leaves it running.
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
  Timer? _scanStop, _hold;
  bool _scanning = false, _connecting = false;
  BleDevice? _bot;
  String _mode = '?', _last = 'Not connected';
  double _speed = 20;   // a calm start (2 Dec 2026: 40 was too fast)
  BleDevice? _lastBot;   // to join again when the robot restarts
  int _retries = 0;
  List<int>? _cal;      // leg angles: LEG left, LEG right, WHEEL left, WHEEL right (from the robot's CAL line)
  String? _problem;

  @override
  void dispose() {
    _hold?.cancel();
    _scanStop?.cancel();
    _scanSub?.cancel();
    _linkSub?.cancel();
    _notifySub?.cancel();
    final b = _bot;
    if (b != null) {
      UniversalBle.write(b.deviceId, _svc, _rx, utf8.encode('S'), withoutResponse: true).catchError((_) {});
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
      _notifySub = UniversalBle.characteristicValueStream(d.deviceId, _tx).listen(_heard);
      await UniversalBle.subscribeNotifications(d.deviceId, _svc, _tx);
      _linkSub?.cancel();
      _linkSub = UniversalBle.connectionStream(d.deviceId).listen((on) {
        if (on || !mounted) return;
        _hold?.cancel(); _hold = null;
        setState(() { _bot = null; _mode = '?'; _last = 'Robot disconnected. Joining again…'; });
        _rejoin();
      });
      _retries = 0;
      _lastBot = d;
      setState(() { _bot = d; _last = 'Connected'; });
      await _send('V${_speed.round()}');
      await _send('?');
      await _send('C?');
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
    _notifySub?.cancel();
    await _connect(d);
    if (_bot == null) _rejoin();
  }

  void _heard(List<int> v) {
    final t = utf8.decode(v, allowMalformed: true).trim();
    if (!mounted || t.isEmpty) return;
    setState(() {
      _last = t;
      if (t.startsWith('MODE ')) _mode = t.substring(5);
      final m = RegExp(r'^STATUS (\w+)').firstMatch(t);
      if (m != null) _mode = m.group(1)!;
      final c = RegExp(r'^CAL (\d+) (\d+) (\d+) (\d+)').firstMatch(t);
      if (c != null) _cal = [for (var i = 1; i <= 4; i++) int.parse(c.group(i)!)];
    });
  }

  Future<void> _send(String cmd) async {
    final b = _bot;
    if (b == null) return;
    try {
      await UniversalBle.write(b.deviceId, _svc, _rx, utf8.encode(cmd), withoutResponse: true);
    } catch (_) {
      if (mounted) setState(() => _last = 'Could not send $cmd');
    }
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
    _send('S');
  }

  Widget _driveButton(IconData icon, String cmd, String label) {
    final on = _bot != null && _mode == 'WHEEL';
    return Listener(
      onPointerDown: on ? (_) => _press(cmd) : null,
      onPointerUp: on ? (_) => _release() : null,
      onPointerCancel: on ? (_) => _release() : null,
      child: Container(
        width: 84, height: 84,
        decoration: BoxDecoration(color: on ? _orange : Colors.white12, borderRadius: BorderRadius.circular(22)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: Colors.white, size: 34),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  Widget _modeButton(String label, String cmd, IconData icon, bool active) => Expanded(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: active ? _orange : const Color(0xFF1B2A44), padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: _bot == null ? null : () { HapticFeedback.mediumImpact(); setState(() => _last = 'Changing…'); _send(cmd); },
          icon: Icon(icon),
          label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      );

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
            TextButton(onPressed: () { _lastBot = null; _linkSub?.cancel(); _send('S'); UniversalBle.disconnect(b.deviceId).catchError((_) {}); setState(() { _bot = null; _last = 'Disconnected'; }); },
                child: const Text('Disconnect', style: TextStyle(color: Colors.white70))),
        ],
      ),
      body: SafeArea(
        child: b == null ? _finder() : ListView(padding: const EdgeInsets.all(18), children: [
          Row(children: [
            const Icon(Icons.bluetooth_connected, color: Color(0xFF3DDC84)),
            const SizedBox(width: 8),
            Expanded(child: Text(b.name ?? 'Altrobyte-Bot', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
            Text('Mode: $_mode', style: const TextStyle(color: Colors.white70)),
          ]),
          const SizedBox(height: 6),
          Text(_last, style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
          const SizedBox(height: 18),
          Row(children: [
            _modeButton('Legs', 'L', Icons.accessibility_new, _mode == 'LEG'),
            const SizedBox(width: 12),
            _modeButton('Wheels', 'W', Icons.directions_car_filled, _mode == 'WHEEL'),
          ]),
          if (_mode != 'WHEEL')
            const Padding(padding: EdgeInsets.only(top: 10), child: Text('Switch to Wheels to drive.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60))),
          const SizedBox(height: 22),
          Center(child: _driveButton(Icons.keyboard_arrow_up, 'F', 'Forward')),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _driveButton(Icons.rotate_left, 'LT', 'Left'),
            const SizedBox(width: 12),
            GestureDetector(
              onTap: () { HapticFeedback.heavyImpact(); _release(); _send('S'); },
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
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white24), padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: () { setState(() => _last = 'Demo running…'); _send('D'); },
            icon: const Icon(Icons.play_arrow),
            label: const Text('Run the demo (legs → wheels → drive → turn → legs)'),
          ),
        ]),
      ),
    );
  }

  /// Calibrate the legs (2 Dec 2026, founder: the legs crossed underneath coming back to LEG mode). Each − / + moves that
  /// leg 2° at once so the pose is seen; Save keeps the four angles in the robot's flash.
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
            const Padding(padding: EdgeInsets.all(8), child: Text('Reading the robot… (needs the new robot code)', style: TextStyle(color: Colors.white54)))
          else ...[
            for (var i = 0; i < 4; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(names[i], style: const TextStyle(color: Colors.white70))),
                  IconButton(
                    color: Colors.white, icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () { setState(() => _cal![i] = (c[i] - 2).clamp(0, 180)); _send('C${keys[i]}${_cal![i]}'); },
                  ),
                  SizedBox(width: 44, child: Text('${c[i]}°', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                  IconButton(
                    color: Colors.white, icon: const Icon(Icons.add_circle_outline),
                    onPressed: () { setState(() => _cal![i] = (c[i] + 2).clamp(0, 180)); _send('C${keys[i]}${_cal![i]}'); },
                  ),
                ]),
              ),
            Row(children: [
              Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: _orange), onPressed: () => _send('CSAVE'), child: const Text('Save on the robot'))),
              const SizedBox(width: 10),
              TextButton(onPressed: () => _send('CRESET'), child: const Text('Reset', style: TextStyle(color: Colors.white70))),
            ]),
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
