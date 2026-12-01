# PCA9685 16-channel servo driver (I2C) for Altron's joints.
import time


class PCA9685:
    def __init__(self, i2c, addr=0x40, freq=50):
        self.i2c, self.addr = i2c, addr
        self._w(0x00, 0x10)                                  # sleep, to set the prescaler
        self._w(0xFE, int(25000000 / (4096 * freq) + 0.5) - 1)
        self._w(0x00, 0x21)                                  # wake, auto-increment
        time.sleep_ms(1)
        self._w(0x00, 0xA1)                                  # restart

    def _w(self, reg, val):
        self.i2c.writeto_mem(self.addr, reg, bytes((val,)))

    def pwm(self, ch, on, off):
        self.i2c.writeto_mem(self.addr, 0x06 + 4 * ch, bytes((on & 0xFF, on >> 8, off & 0xFF, off >> 8)))

    def servo(self, ch, angle, min_us=500, max_us=2500):
        us = min_us + (max_us - min_us) * angle / 180
        self.pwm(ch, 0, int(us * 4096 / 20000))
