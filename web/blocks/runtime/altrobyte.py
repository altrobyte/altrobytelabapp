# Altrobyte Blocks runtime for the ESP32 brain block (MicroPython). The block editor (altrobytelab.com/blocks) writes
# main.py, which does "import altrobyte as ab" and calls the functions below. Every block in the editor is one call here.
# Ports: each port is one 4-pin connector (5V, GND, SIG1, SIG2). The pin map is the brain block's PCB: change PORTS
# here and in the hardware spec together.
import time
from machine import Pin, PWM, ADC

VERSION = '1.0'

PORTS = {1: (32, 33), 2: (34, 35), 3: (25, 26), 4: (27, 14), 5: (16, 17), 6: (21, 22)}
INPUT_ONLY = (2,)        # GPIO 34/35 can only read: sensors, not LEDs, servos or the distance block
ANALOG = (1, 2, 3, 4)    # ports with an ADC; P1 and P2 are the steady ones (ADC1)
I2C_PORT = 6             # the screen and Altron's servo board plug in here (SIG1 = SDA, SIG2 = SCL)

# Altron, the humanoid: one PCA9685 servo board on P6, a joint per channel. Match this to Altron's wiring.
ALTRON_JOINTS = {'head': 0, 'left_arm': 1, 'left_elbow': 2, 'right_arm': 3, 'right_elbow': 4, 'left_leg': 5, 'right_leg': 6}
ALTRON_HOME = 90

COLOURS = {'red': (255, 0, 0), 'green': (0, 255, 0), 'blue': (0, 0, 255), 'yellow': (255, 160, 0),
           'white': (255, 255, 255), 'purple': (160, 0, 255), 'orange': (255, 80, 0), 'off': (0, 0, 0)}
BRIGHTNESS = 0.35        # WS2812 LEDs are blinding at full power
TONES = {'low': 440, 'mid': 880, 'high': 1760}

_objs = {}
_t0 = time.ticks_ms()


class BlockError(ValueError):
    """A mistake in how the blocks are plugged or used: the message is shown to the learner as it is."""


def _pin(port, n=0):
    if port not in PORTS:
        raise BlockError('There is no port P%s. The brain has P1 to P6.' % port)
    return PORTS[port][n]


def _get(key, make):
    o = _objs.get(key)
    if o is None:
        o = make()
        _objs[key] = o
    return o


def _out(port, n=0, what='this block'):
    if port in INPUT_ONLY:
        raise BlockError('P%d can only read sensors. Plug %s into P1, P3, P4 or P5.' % (port, what))
    return _get(('out', port, n), lambda: Pin(_pin(port, n), Pin.OUT, value=0))


def _in(port, n=0):
    return _get(('in', port, n), lambda: Pin(_pin(port, n), Pin.IN))


def _pwm(port, n, freq, what):
    if port in INPUT_ONLY:
        raise BlockError('P%d can only read sensors. Plug %s into P1, P3, P4 or P5.' % (port, what))
    return _get(('pwm', port, n), lambda: PWM(Pin(_pin(port, n)), freq=freq, duty_u16=0))


def _percent(port, what):
    if port not in ANALOG:
        raise BlockError('%s gives a level, so it needs P1 or P2 (P%d cannot read levels).' % (what, port))

    def make():
        a = ADC(Pin(_pin(port)))
        try:
            a.atten(ADC.ATTN_11DB)   # the full 0-3.3 V range
        except Exception:
            pass
        return a
    return round(_get(('adc', port), make).read_u16() * 100 / 65535)


# ---- brain ----

def wait(seconds):
    time.sleep_ms(int(max(0, seconds) * 1000))


def tick():
    """Called once per loop turn: a breath for Bluetooth and a stop that still works."""
    time.sleep_ms(2)


def seconds():
    return round(time.ticks_diff(time.ticks_ms(), _t0) / 1000, 1)


def log(*parts):
    msg = ' '.join(str(p) for p in parts)
    print(msg)
    try:
        import ab_ble
        ab_ble.send(msg + '\n')
    except Exception:
        pass


def all_off():
    """Everything safe: LEDs dark, motors and buzzers quiet. Called when a program stops with a mistake."""
    for key, o in list(_objs.items()):
        try:
            kind = key[0] if isinstance(key, tuple) else key
            if kind == 'out':
                o.value(0)
            elif kind == 'pwm':
                o.duty_u16(0)
            elif kind == 'np':
                o.fill((0, 0, 0))
                o.write()
        except Exception:
            pass


def fail(e):
    all_off()
    if isinstance(e, BlockError):
        msg = str(e)
    elif isinstance(e, OSError) and e.args and e.args[0] in (19, 116, 110):   # ENODEV / ETIMEDOUT: nothing answered
        msg = 'A block did not answer. Check that it is plugged into the port your program uses.'
    elif isinstance(e, ZeroDivisionError):
        msg = 'Your program divided by zero.'
    elif isinstance(e, NameError):
        msg = 'A variable was used before it was set: ' + str(e)
    else:
        msg = '%s: %s' % (type(e).__name__, e)
    log('Error: ' + msg)


# ---- input ----

def button(port):
    return _in(port).value() == 0          # the block has its own pull-up: pressed pulls SIG1 to ground


def knob(port):
    return _percent(port, 'The knob')


def light(port):
    return _percent(port, 'The light sensor')


def soil(port):
    return 100 - _percent(port, 'The soil sensor')   # capacitive probes read lower when wet


def motion(port):
    return _in(port).value() == 1


def line(port, side='left'):
    return _in(port, 0 if side == 'left' else 1).value() == 1   # IR modules read 1 over black


def distance(port):
    import machine
    trig = _out(port, 0, 'the distance block')
    echo = _in(port, 1)
    trig.value(0)
    time.sleep_us(2)
    trig.value(1)
    time.sleep_us(10)
    trig.value(0)
    t = machine.time_pulse_us(echo, 1, 30000)
    if t < 0:
        return 400          # nothing within range
    return round(t / 58)


_dht = {}


def _climate(port):
    import dht
    s = _get(('dht', port), lambda: dht.DHT11(Pin(_pin(port))))
    now = time.ticks_ms()
    last = _dht.get(port)
    if last is None or time.ticks_diff(now, last[0]) > 2000:   # the DHT11 needs 2 s between readings
        try:
            s.measure()
            _dht[port] = (now, s.temperature(), s.humidity())
        except OSError:
            if last is None:
                raise BlockError('The temperature block on P%d did not answer. Check the plug.' % port)
    return _dht[port]


def temperature(port):
    return _climate(port)[1]


def humidity(port):
    return _climate(port)[2]


# ---- output ----

def led(port, on):
    _out(port, 0, 'the LED').value(1 if on else 0)


def relay(port, on):
    _out(port, 0, 'the relay').value(1 if on else 0)


def _np(port, n):
    import neopixel
    if port in INPUT_ONLY:
        raise BlockError('P%d can only read sensors. Plug the light into P1, P3, P4 or P5.' % port)
    return _get(('np', port, n), lambda: neopixel.NeoPixel(Pin(_pin(port)), n))


def _colour(name):
    r, g, b = COLOURS.get(name, COLOURS['white'])
    return (int(r * BRIGHTNESS), int(g * BRIGHTNESS), int(b * BRIGHTNESS))


def rgb(port, colour):
    np = _np(port, 1)
    np[0] = _colour(colour)
    np.write()


def traffic(port, show):
    np = _np(port, 3)                       # three LEDs: red, yellow, green (top to bottom)
    for i, name in enumerate(('red', 'yellow', 'green')):
        np[i] = _colour(name) if show == name else (0, 0, 0)
    np.write()


def buzzer(port, on, freq=2000):
    p = _pwm(port, 0, freq, 'the buzzer')
    if on:
        p.freq(freq)
        p.duty_u16(32768)
    else:
        p.duty_u16(0)


def beep(port, seconds=0.2, tone='mid'):
    buzzer(port, True, TONES.get(tone, tone) if not isinstance(tone, int) else tone)
    wait(seconds)
    buzzer(port, False)


_lines = ['', '', '', '']


def _i2c():
    from machine import I2C
    sda, scl = PORTS[I2C_PORT]
    return _get('i2c', lambda: I2C(0, sda=Pin(sda), scl=Pin(scl), freq=400000))


def _screen():
    def make():
        from ssd1306 import SSD1306
        try:
            return SSD1306(_i2c())
        except OSError:
            raise BlockError('No screen found. Plug the screen block into P6.')
    return _get('oled', make)


def screen(text, line=1):
    d = _screen()
    line = min(4, max(1, int(line)))
    _lines[line - 1] = str(text)[:16]
    d.fill(0)
    for i, t in enumerate(_lines):
        d.text(t, 0, i * 16)
    d.show()


def screen_clear():
    d = _screen()
    for i in range(4):
        _lines[i] = ''
    d.fill(0)
    d.show()


# ---- motion ----

def _servo_us(port, us, what='the servo'):
    p = _pwm(port, 0, 50, what)
    p.duty_ns(int(us * 1000))


def servo(port, angle):
    angle = min(180, max(0, angle))
    _servo_us(port, 500 + angle * 2000 / 180)


def motor(port, speed):
    """speed -100..100 on a two-input driver (SIG1 forward, SIG2 backward)."""
    speed = min(100, max(-100, speed))
    a = _pwm(port, 0, 1000, 'the motor')
    b = _pwm(port, 1, 1000, 'the motor')
    duty = int(abs(speed) * 65535 / 100)
    a.duty_u16(duty if speed > 0 else 0)
    b.duty_u16(duty if speed < 0 else 0)


# ---- robot car ----

_car = {'kind': 'servo', 'left': 3, 'right': 4}


def car_setup(kind='servo', left=3, right=4):
    _car.update(kind=kind, left=left, right=right)


def _wheels(left, right):
    if _car['kind'] == 'servo':          # continuous-rotation servos: 1500 us stops, the right one is mirrored
        _servo_us(_car['left'], 1500 + left * 5, 'a wheel')
        _servo_us(_car['right'], 1500 - right * 5, 'a wheel')
    else:
        motor(_car['left'], left)
        motor(_car['right'], right)


def car(direction, speed=60):
    s = min(100, max(0, speed))
    _wheels(*{'forward': (s, s), 'backward': (-s, -s), 'left': (-s, s), 'right': (s, -s)}.get(direction, (0, 0)))


def car_stop():
    _wheels(0, 0)


# ---- Altron, the humanoid ----

def _altron():
    def make():
        from pca9685 import PCA9685
        try:
            return PCA9685(_i2c())
        except OSError:
            raise BlockError("Altron's servo board did not answer. Plug Altron into P6.")
    return _get('altron', make)


def altron_joint(joint, angle):
    if joint not in ALTRON_JOINTS:
        raise BlockError('Altron has no joint called %s.' % joint)
    _altron().servo(ALTRON_JOINTS[joint], min(180, max(0, angle)))


def _pose(steps, pause=0.35):
    for step in steps:
        for joint, angle in step.items():
            altron_joint(joint, angle)
        wait(pause)


def altron(gesture):
    home = dict((j, ALTRON_HOME) for j in ALTRON_JOINTS)
    if gesture == 'home':
        _pose([home])
    elif gesture == 'wave':
        _pose([{'right_arm': 170}] + [{'right_elbow': 60}, {'right_elbow': 120}] * 3 + [{'right_arm': 90, 'right_elbow': 90}])
    elif gesture == 'namaste':
        _pose([{'left_arm': 130, 'right_arm': 50, 'left_elbow': 40, 'right_elbow': 140}, {'head': 70}, {'head': 90}], 0.6)
        _pose([home])
    elif gesture == 'dance':
        for _ in range(3):
            _pose([{'left_arm': 150, 'right_arm': 30, 'head': 70}, {'left_arm': 30, 'right_arm': 150, 'head': 110}], 0.4)
        _pose([home])
    elif gesture == 'look_left':
        altron_joint('head', 140)
    elif gesture == 'look_right':
        altron_joint('head', 40)
    else:
        raise BlockError('Altron does not know the move %s.' % gesture)
