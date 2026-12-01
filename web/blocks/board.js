// Talking to the brain block from the browser. USB: Web Serial and MicroPython's raw REPL (Chrome or Edge on a
// computer). Bluetooth: Web Bluetooth and the Nordic UART service in runtime/ab_ble.py (Chrome on Android, Chrome or
// Edge on a computer). iPhone and iPad browsers have neither, so the page offers the file instead.
(function (root) {
  const enc = new TextEncoder();
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const NUS = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  const RX = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  const TX = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';
  const RUNTIME = ['altrobyte.py', 'ab_ble.py', 'ssd1306.py', 'pca9685.py', 'boot.py'];
  const RUNTIME_VERSION = '1.0';

  // bytes -> a Python bytes literal, printable ASCII kept as it is
  function pyBytes(u8) {
    let s = "b'";
    for (const c of u8) {
      if (c === 92) s += '\\\\';
      else if (c === 39) s += "\\'";
      else if (c >= 32 && c < 127) s += String.fromCharCode(c);
      else s += '\\x' + c.toString(16).padStart(2, '0');
    }
    return s + "'";
  }

  class UsbBoard {
    constructor(onOutput, onGone) { this.kind = 'usb'; this.onOutput = onOutput; this.onGone = onGone; this.buf = ''; this.quiet = false; }
    static supported() { return 'serial' in navigator; }
    async connect() {
      this.port = await navigator.serial.requestPort();
      await this.port.open({ baudRate: 115200 });
      this.writer = this.port.writable.getWriter();
      this.reader = this.port.readable.getReader();
      this.reading = this.readLoop();
    }
    async readLoop() {
      const dec = new TextDecoder();
      try {
        for (;;) {
          const { value, done } = await this.reader.read();
          if (done) break;
          const s = dec.decode(value, { stream: true });
          this.buf += s;
          if (this.buf.length > 200000) this.buf = this.buf.slice(-100000);
          if (!this.quiet) this.onOutput(s);
        }
      } catch (e) { /* unplugged */ }
      this.onGone();
    }
    async write(str) {
      const b = enc.encode(str);
      for (let i = 0; i < b.length; i += 256) { await this.writer.write(b.slice(i, i + 256)); if (b.length > 256) await sleep(8); }
    }
    async waitFor(text, ms) {
      const t0 = Date.now();
      while (!this.buf.includes(text)) {
        if (Date.now() - t0 > ms) throw new Error('The board did not answer. Press its reset button and try again.');
        await sleep(15);
      }
      const i = this.buf.indexOf(text) + text.length;
      const got = this.buf.slice(0, i);
      this.buf = this.buf.slice(i);
      return got;
    }
    async enterRaw() {
      this.quiet = true;
      await this.write('\r\x03\x03');
      await sleep(150);
      this.buf = '';
      await this.write('\x01');
      try { await this.waitFor('raw REPL; CTRL-B to exit\r\n>', 2500); }
      catch (e) { // a busy program: interrupt again
        await this.write('\x03\x03\x02'); await sleep(300); this.buf = ''; await this.write('\x01');
        await this.waitFor('raw REPL; CTRL-B to exit\r\n>', 4000);
      }
    }
    async exec(code, ms = 10000) {
      this.buf = '';
      await this.write(code);
      await this.write('\x04');
      const r = await this.waitFor('\x04>', ms);
      const k = r.indexOf('OK');
      if (k < 0) throw new Error('The board did not take the program.');
      const [out, err] = r.slice(k + 2, -2).split('\x04');
      if (err && err.trim()) { const e = new Error(err.trim().split('\n').pop()); e.board = err; throw e; }
      return out;
    }
    async writeFile(name, text) {
      const b = enc.encode(text);
      await this.exec(`f=open('${name}','wb')`);
      for (let i = 0; i < b.length; i += 200) await this.exec(`f.write(${pyBytes(b.slice(i, i + 200))})`);
      await this.exec('f.close()');
    }
    async hasRuntime() {
      try { return (await this.exec("import altrobyte\nprint(altrobyte.VERSION)")).trim() === RUNTIME_VERSION; } catch (e) { return false; }
    }
    // Copies the runtime to a board that has MicroPython but not our files yet (once per brain block).
    async install(step) {
      for (const [i, f] of RUNTIME.entries()) {
        step(`Setting up the board: ${i + 1} of ${RUNTIME.length}`);
        const res = await fetch('/blocks/runtime/' + f, { cache: 'no-cache' });
        if (!res.ok) throw new Error('Could not fetch the board files. Check the internet.');
        await this.writeFile(f, await res.text());
      }
    }
    async run(code, step) {
      step('Talking to the board…');
      try { await this.enterRaw(); }
      catch (e) { this.quiet = false; throw new Error('No MicroPython answered on this USB port. Is this a brain block? See "Set up a new board".'); }
      try {
        if (!(await this.hasRuntime())) await this.install(step);
        step('Sending your program…');
        await this.writeFile('main.py', code);
      } finally {
        await this.write('\x02');
        await sleep(80);
        this.quiet = false;
      }
      await this.write('\x04'); // soft reset: boot.py, then main.py
    }
    async stop() { await this.write('\r\x03\x03'); }
    async disconnect() {
      try { await this.reader.cancel(); } catch (e) {}
      try { this.writer.releaseLock(); } catch (e) {}
      try { await this.port.close(); } catch (e) {}
    }
    get name() { return 'USB'; }
  }

  class BleBoard {
    constructor(onOutput, onGone) { this.kind = 'ble'; this.onOutput = onOutput; this.onGone = onGone; this.wanted = true; }
    static supported() { return 'bluetooth' in navigator; }
    async connect() {
      this.dev = await navigator.bluetooth.requestDevice({ filters: [{ namePrefix: 'Altrobyte' }], optionalServices: [NUS] });
      this.dev.addEventListener('gattserverdisconnected', () => this.lost());
      await this.attach();
    }
    async attach() {
      const server = await this.dev.gatt.connect();
      const svc = await server.getPrimaryService(NUS);
      this.rx = await svc.getCharacteristic(RX);
      this.tx = await svc.getCharacteristic(TX);
      const dec = new TextDecoder();
      this.tx.addEventListener('characteristicvaluechanged', (e) => this.onOutput(dec.decode(e.target.value, { stream: true })));
      await this.tx.startNotifications();
    }
    // The board restarts after every upload and Stop, which drops Bluetooth: join it again by itself.
    async lost() {
      if (!this.wanted || this.rejoining) return;
      this.rejoining = true;
      for (let i = 0; i < 8 && this.wanted; i++) {
        await sleep(1200);
        try { await this.attach(); this.rejoining = false; this.onOutput(''); return; } catch (e) { /* still restarting */ }
      }
      this.rejoining = false;
      if (this.wanted) this.onGone();
    }
    async send(bytes) { await this.rx.writeValueWithResponse(bytes); }
    async run(code, step) {
      step('Sending your program over Bluetooth…');
      const b = enc.encode(code);
      await this.send(enc.encode('\x01B'));
      for (let i = 0; i < b.length; i += 180) { await this.send(b.slice(i, i + 180)); step(`Sending… ${Math.min(100, Math.round(((i + 180) / b.length) * 100))}%`); }
      await this.send(enc.encode('\x01E'));
    }
    async stop() { await this.send(enc.encode('\x01S')); }
    async disconnect() { this.wanted = false; try { this.dev.gatt.disconnect(); } catch (e) {} }
    get name() { return this.dev ? this.dev.name : 'Bluetooth'; }
  }

  root.AltroBoard = { UsbBoard, BleBoard, pyBytes };
})(window);
