# A small SSD1306 OLED driver (128x64, I2C) for the screen block.
import framebuf


class SSD1306(framebuf.FrameBuffer):
    def __init__(self, i2c, addr=0x3C, width=128, height=64):
        self.i2c, self.addr, self.width, self.height = i2c, addr, width, height
        self.pages = height // 8
        self.buf = bytearray(self.pages * width)
        super().__init__(self.buf, width, height, framebuf.MONO_VLSB)
        for c in (0xAE, 0x20, 0x00, 0x40, 0xA1, 0xA8, height - 1, 0xC8, 0xD3, 0x00, 0xDA, 0x12 if height == 64 else 0x02,
                  0xD5, 0x80, 0xD9, 0xF1, 0xDB, 0x30, 0x81, 0xFF, 0xA4, 0xA6, 0x8D, 0x14, 0xAF):
            self._cmd(c)
        self.fill(0)
        self.show()

    def _cmd(self, c):
        self.i2c.writeto(self.addr, bytes((0x80, c)))

    def show(self):
        for c in (0x21, 0, self.width - 1, 0x22, 0, self.pages - 1):
            self._cmd(c)
        self.i2c.writeto(self.addr, b'\x40' + self.buf)
