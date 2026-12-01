# Bluetooth link for the block editor (phones and tablets, where there is no USB). Started by boot.py.
# Nordic UART service: the editor writes to RX, the board notifies on TX. A write is either a command
# (\x01B begin a program, \x01E end it: save main.py and restart, \x01S stop: park main.py and restart)
# or a piece of the program between B and E.
import bluetooth
import machine
import os
from micropython import const

_IRQ_CONNECT = const(1)
_IRQ_DISCONNECT = const(2)
_IRQ_WRITE = const(3)
_NUS = bluetooth.UUID('6E400001-B5A3-F393-E0A9-E50E24DCCA9E')
_RX = (bluetooth.UUID('6E400002-B5A3-F393-E0A9-E50E24DCCA9E'), bluetooth.FLAG_WRITE)
_TX = (bluetooth.UUID('6E400003-B5A3-F393-E0A9-E50E24DCCA9E'), bluetooth.FLAG_NOTIFY | bluetooth.FLAG_READ)

_link = None


class _Link:
    def __init__(self):
        self.ble = bluetooth.BLE()
        self.ble.active(True)
        ((self.tx, self.rx),) = self.ble.gatts_register_services(((_NUS, (_TX, _RX)),))
        self.ble.gatts_set_buffer(self.rx, 256)
        self.conns = set()
        self.prog = None
        self.name = 'Altrobyte-' + ''.join('%02X' % b for b in machine.unique_id()[-2:])
        self.ble.config(gap_name=self.name)
        self.ble.irq(self._irq)
        self._advertise()

    def _advertise(self):
        n = self.name.encode()
        self.ble.gap_advertise(100000, adv_data=bytes((2, 1, 6, len(n) + 1, 9)) + n)

    def _irq(self, event, data):
        if event == _IRQ_CONNECT:
            self.conns.add(data[0])
        elif event == _IRQ_DISCONNECT:
            self.conns.discard(data[0])
            self._advertise()
        elif event == _IRQ_WRITE and data[1] == self.rx:
            self._got(self.ble.gatts_read(self.rx))

    def _got(self, d):
        if d == b'\x01B':
            self.prog = bytearray()
        elif d == b'\x01E' and self.prog is not None:
            with open('main.py', 'wb') as f:
                f.write(self.prog)
            self.prog = None
            machine.reset()
        elif d == b'\x01S':
            try:
                os.rename('main.py', 'stopped.py')
            except OSError:
                pass
            machine.reset()
        elif self.prog is not None:
            self.prog.extend(d)

    def send(self, text):
        b = text.encode()
        for c in self.conns:
            for i in range(0, len(b), 20):
                try:
                    self.ble.gatts_notify(c, self.tx, b[i:i + 20])
                except OSError:
                    pass


def start():
    global _link
    if _link is None:
        _link = _Link()
    return _link.name


def send(text):
    if _link is not None and _link.conns:
        _link.send(text)
