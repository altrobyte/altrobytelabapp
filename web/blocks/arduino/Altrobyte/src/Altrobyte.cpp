// Altrobyte Blocks library for Arduino (ESP32 brain block): see Altrobyte.h. Mirrors runtime/altrobyte.py.
// Needs, from the Library Manager: Adafruit NeoPixel, DHT sensor library, Adafruit SSD1306 (with Adafruit GFX),
// Adafruit PWM Servo Driver Library. Works with the ESP32 Arduino core 2.x and 3.x.
#include "Altrobyte.h"
#include <Wire.h>
#include <Adafruit_NeoPixel.h>
#include <DHT.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <Adafruit_PWMServoDriver.h>
#if defined(__has_include)
#if __has_include(<esp_arduino_version.h>)
#include <esp_arduino_version.h>
#endif
#endif
#ifndef ESP_ARDUINO_VERSION_MAJOR
#define ESP_ARDUINO_VERSION_MAJOR 2
#endif

Altrobyte ab;

// SIG1 and SIG2 of each port, index 1-6 (the brain block's PCB)
static const int SIG[7][2] = {{-1, -1}, {32, 33}, {34, 35}, {25, 26}, {27, 14}, {16, 17}, {21, 22}};
static const int I2C_PORT = 6;            // the screen and Altron's servo board: SIG1 = SDA, SIG2 = SCL
static const float BRIGHTNESS = 0.35;     // WS2812 LEDs are blinding at full power
static const int RES = 14;                // PWM resolution: duty 0-16383
static const uint32_t FULL = (1 << RES) - 1;

// ---- small helpers ----

void Altrobyte::say(const String& msg) {
  // a plugging mistake: say it once in the Serial Monitor (the Python board stops; a sketch keeps going)
  static String last;
  if (msg == last) return;
  last = msg;
  Serial.println("Error: " + msg);
}

bool Altrobyte::ok(int port) {
  if (port >= 1 && port <= 6) return true;
  say(String("There is no port P") + port + ". The brain has P1 to P6.");
  return false;
}

int Altrobyte::pin(int port, int n) { return SIG[port][n]; }

bool Altrobyte::canWrite(int port, const char* what) {
  if (!ok(port)) return false;
  if (port == 2) {   // GPIO 34/35 can only read
    say(String("P2 can only read sensors. Plug ") + what + " into P1, P3, P4 or P5.");
    return false;
  }
  return true;
}

static uint64_t outputs = 0;   // pins already set as outputs
static void asOutput(int p) {
  if (!(outputs & (1ULL << p))) { pinMode(p, OUTPUT); outputs |= 1ULL << p; }
}
static void asInput(int p) {
  if (outputs & (1ULL << p)) outputs &= ~(1ULL << p);
  pinMode(p, INPUT);
}

int Altrobyte::percent(int port, const char* what) {
  if (!ok(port)) return 0;
  if (port > 4) {
    say(String(what) + " gives a level, so it needs P1 or P2 (P" + port + " cannot read levels).");
    return 0;
  }
  return (int)lround(analogRead(pin(port)) * 100.0 / 4095);   // the core's default: 12 bits, full 0-3.3 V
}

// PWM by pin. Core 3.x picks the timers itself; on 2.x every pin gets an even channel, so each has its own timer
// (a servo's 50 Hz and a buzzer's 2 kHz must not share one).
struct PwmPin { int pin; int ch; uint32_t freq; };
static PwmPin pwms[8];
static int npwm = 0;

void Altrobyte::pwm(int p, uint32_t freq, uint32_t duty) {
  PwmPin* w = nullptr;
  for (int i = 0; i < npwm; i++) if (pwms[i].pin == p) w = &pwms[i];
  if (!w) {
    if (npwm >= 8) { say("Too many motors, servos and buzzers: the brain can drive 8 at once."); return; }
    w = &pwms[npwm];
    w->pin = p; w->ch = npwm * 2; w->freq = freq;
    npwm++;
    outputs &= ~(1ULL << p);
#if ESP_ARDUINO_VERSION_MAJOR >= 3
    ledcAttach(p, freq, RES);
#else
    ledcSetup(w->ch, freq, RES);
    ledcAttachPin(p, w->ch);
#endif
  } else if (w->freq != freq) {
    w->freq = freq;
#if ESP_ARDUINO_VERSION_MAJOR >= 3
    ledcChangeFrequency(p, freq, RES);
#else
    ledcChangeFrequency(w->ch, freq, RES);
#endif
  }
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcWrite(p, duty);
#else
  ledcWrite(w->ch, duty);
#endif
}

// ---- brain ----

void Altrobyte::begin() {
  Serial.begin(115200);
  delay(20);
}

// ---- sensors ----

bool Altrobyte::button(int port) {
  if (!ok(port)) return false;
  asInput(pin(port));
  return digitalRead(pin(port)) == LOW;   // the block has its own pull-up: pressed pulls SIG1 to ground
}

int Altrobyte::knob(int port) { return percent(port, "The knob"); }
int Altrobyte::light(int port) { return percent(port, "The light sensor"); }
int Altrobyte::soil(int port) { return 100 - percent(port, "The soil sensor"); }   // capacitive probes read lower when wet

bool Altrobyte::motion(int port) {
  if (!ok(port)) return false;
  asInput(pin(port));
  return digitalRead(pin(port)) == HIGH;
}

bool Altrobyte::line(int port, const char* side) {
  if (!ok(port)) return false;
  int p = pin(port, strcmp(side, "left") == 0 ? 0 : 1);
  asInput(p);
  return digitalRead(p) == HIGH;          // IR modules read HIGH over black
}

int Altrobyte::distance(int port) {
  if (!canWrite(port, "the distance block")) return 400;
  int trig = pin(port, 0), echo = pin(port, 1);
  asOutput(trig);
  asInput(echo);
  digitalWrite(trig, LOW);
  delayMicroseconds(2);
  digitalWrite(trig, HIGH);
  delayMicroseconds(10);
  digitalWrite(trig, LOW);
  unsigned long t = pulseIn(echo, HIGH, 30000);
  if (t == 0) return 400;                 // nothing within range
  return (int)lround(t / 58.0);
}

static DHT* dhts[7];
static unsigned long dhtAt[7];
static int dhtT[7], dhtH[7];
static bool dhtHave[7];

bool Altrobyte::climate(int port) {
  if (!ok(port)) return false;
  if (!dhts[port]) { dhts[port] = new DHT(pin(port), DHT11); dhts[port]->begin(); }
  if (!dhtHave[port] || millis() - dhtAt[port] > 2000) {   // the DHT11 needs 2 s between readings
    float t = dhts[port]->readTemperature(), h = dhts[port]->readHumidity();
    if (!isnan(t) && !isnan(h)) {
      dhtT[port] = (int)lround(t); dhtH[port] = (int)lround(h);
      dhtHave[port] = true; dhtAt[port] = millis();
    } else if (!dhtHave[port]) {
      say(String("The temperature block on P") + port + " did not answer. Check the plug.");
      return false;
    }
  }
  return true;
}

int Altrobyte::temperature(int port) { return climate(port) ? dhtT[port] : 0; }
int Altrobyte::humidity(int port) { return climate(port) ? dhtH[port] : 0; }

// ---- lights and sound ----

void Altrobyte::led(int port, int state) {
  if (!canWrite(port, "the LED")) return;
  asOutput(pin(port));
  digitalWrite(pin(port), state ? HIGH : LOW);
}

void Altrobyte::relay(int port, int state) {
  if (!canWrite(port, "the relay")) return;
  asOutput(pin(port));
  digitalWrite(pin(port), state ? HIGH : LOW);
}

static Adafruit_NeoPixel* strips[7];

static Adafruit_NeoPixel* strip(int p, int port, int n) {
  if (!strips[port]) { strips[port] = new Adafruit_NeoPixel(n, p, NEO_GRB + NEO_KHZ800); strips[port]->begin(); }
  return strips[port];
}

static uint32_t colour(const char* name) {
  struct { const char* name; uint8_t r, g, b; } table[] = {
      {"red", 255, 0, 0}, {"green", 0, 255, 0}, {"blue", 0, 0, 255}, {"yellow", 255, 160, 0},
      {"white", 255, 255, 255}, {"purple", 160, 0, 255}, {"orange", 255, 80, 0}, {"off", 0, 0, 0}};
  uint8_t r = 255, g = 255, b = 255;   // an unknown name shows white, as on the Python board
  for (auto& c : table) if (strcmp(c.name, name) == 0) { r = c.r; g = c.g; b = c.b; }
  return Adafruit_NeoPixel::Color(r * BRIGHTNESS, g * BRIGHTNESS, b * BRIGHTNESS);
}

void Altrobyte::rgb(int port, const char* name) {
  if (!canWrite(port, "the light")) return;
  Adafruit_NeoPixel* s = strip(pin(port), port, 1);
  s->setPixelColor(0, colour(name));
  s->show();
}

void Altrobyte::traffic(int port, const char* show) {
  if (!canWrite(port, "the light")) return;
  Adafruit_NeoPixel* s = strip(pin(port), port, 3);   // three LEDs: red, yellow, green (top to bottom)
  const char* names[] = {"red", "yellow", "green"};
  for (int i = 0; i < 3; i++) s->setPixelColor(i, strcmp(show, names[i]) == 0 ? colour(names[i]) : 0);
  s->show();
}

void Altrobyte::buzzer(int port, int state) {
  if (!canWrite(port, "the buzzer")) return;
  pwm(pin(port), 2000, state ? FULL / 2 : 0);
}

void Altrobyte::beep(int port, const char* tone, unsigned long ms) {
  if (!canWrite(port, "the buzzer")) return;
  uint32_t f = strcmp(tone, "low") == 0 ? 440 : strcmp(tone, "high") == 0 ? 1760 : 880;
  pwm(pin(port), f, FULL / 2);
  delay(ms);
  pwm(pin(port), f, 0);
}

static TwoWire* i2c() {
  static bool started = false;
  if (!started) { Wire.begin(SIG[I2C_PORT][0], SIG[I2C_PORT][1]); Wire.setClock(400000); started = true; }
  return &Wire;
}

static bool answers(uint8_t addr) {
  i2c()->beginTransmission(addr);
  return i2c()->endTransmission() == 0;
}

static Adafruit_SSD1306* oled;
static String lines[4];

static Adafruit_SSD1306* display() {
  if (!oled && answers(0x3C)) {
    oled = new Adafruit_SSD1306(128, 64, i2c(), -1);
    if (!oled->begin(SSD1306_SWITCHCAPVCC, 0x3C)) { delete oled; oled = nullptr; }
  }
  return oled;
}

void Altrobyte::screen(int line, const String& text) {
  Adafruit_SSD1306* d = display();
  if (!d) { say("No screen found. Plug the screen block into P6."); return; }
  line = constrain(line, 1, 4);
  lines[line - 1] = text.substring(0, 16);
  d->clearDisplay();
  d->setTextSize(1);
  d->setTextColor(SSD1306_WHITE);
  for (int i = 0; i < 4; i++) { d->setCursor(0, i * 16); d->print(lines[i]); }
  d->display();
}

void Altrobyte::screenClear() {
  Adafruit_SSD1306* d = display();
  if (!d) { say("No screen found. Plug the screen block into P6."); return; }
  for (int i = 0; i < 4; i++) lines[i] = "";
  d->clearDisplay();
  d->display();
}

// ---- motion ----

void Altrobyte::servoUs(int port, float us, const char* what) {
  if (!canWrite(port, what)) return;
  pwm(pin(port), 50, (uint32_t)(us / 20000.0 * FULL));
}

void Altrobyte::servo(int port, float angle) {
  angle = constrain(angle, 0, 180);
  servoUs(port, 500 + angle * 2000 / 180, "the servo");
}

void Altrobyte::motor(int port, float speed) {
  // a two-input driver: SIG1 forward, SIG2 backward
  if (!canWrite(port, "the motor")) return;
  speed = constrain(speed, -100, 100);
  uint32_t duty = (uint32_t)(fabs(speed) * FULL / 100);
  pwm(pin(port, 0), 1000, speed > 0 ? duty : 0);
  pwm(pin(port, 1), 1000, speed < 0 ? duty : 0);
}

// ---- robot car ----

static bool carServo = true;
static int carLeft = 3, carRight = 4;

void Altrobyte::carSetup(const char* kind, int left, int right) {
  carServo = strcmp(kind, "motor") != 0;
  carLeft = left;
  carRight = right;
}

void Altrobyte::wheels(float left, float right) {
  if (carServo) {   // continuous-rotation servos: 1500 us stops, the right one is mirrored
    servoUs(carLeft, 1500 + left * 5, "a wheel");
    servoUs(carRight, 1500 - right * 5, "a wheel");
  } else {
    motor(carLeft, left);
    motor(carRight, right);
  }
}

void Altrobyte::car(const char* direction, float speed) {
  float s = constrain(speed, 0, 100);
  if (strcmp(direction, "forward") == 0) wheels(s, s);
  else if (strcmp(direction, "backward") == 0) wheels(-s, -s);
  else if (strcmp(direction, "left") == 0) wheels(-s, s);
  else if (strcmp(direction, "right") == 0) wheels(s, -s);
  else wheels(0, 0);
}

void Altrobyte::carStop() { wheels(0, 0); }

// ---- Altron, the humanoid: one PCA9685 servo board on P6, a joint per channel. Match this to Altron's wiring. ----

static const char* JOINTS[] = {"head", "left_arm", "left_elbow", "right_arm", "right_elbow", "left_leg", "right_leg"};
static const int NJOINTS = 7;
static const float HOME = 90;
static Adafruit_PWMServoDriver* servoBoard;

void Altrobyte::altronJoint(const char* joint, float angle) {
  int ch = -1;
  for (int i = 0; i < NJOINTS; i++) if (strcmp(JOINTS[i], joint) == 0) ch = i;
  if (ch < 0) { say(String("Altron has no joint called ") + joint + "."); return; }
  if (!servoBoard) {
    if (!answers(0x40)) { say("Altron's servo board did not answer. Plug Altron into P6."); return; }
    servoBoard = new Adafruit_PWMServoDriver(0x40, *i2c());
    servoBoard->begin();
    servoBoard->setPWMFreq(50);
  }
  float us = 500 + 2000 * constrain(angle, 0, 180) / 180;
  servoBoard->setPWM(ch, 0, (uint16_t)(us * 4096 / 20000));
}

void Altrobyte::pose(const char* joints[], const float angles[], int n, unsigned long pause) {
  for (int i = 0; i < n; i++) altronJoint(joints[i], angles[i]);
  delay(pause);
}

void Altrobyte::altron(const char* move) {
  const float homes[] = {HOME, HOME, HOME, HOME, HOME, HOME, HOME};
  if (strcmp(move, "home") == 0) {
    pose(JOINTS, homes, NJOINTS, 350);
  } else if (strcmp(move, "wave") == 0) {
    const char* arm[] = {"right_arm"}; const float up[] = {170};
    const char* elbow[] = {"right_elbow"}; const float in[] = {60}, out[] = {120};
    const char* both[] = {"right_arm", "right_elbow"}; const float down[] = {90, 90};
    pose(arm, up, 1, 350);
    for (int i = 0; i < 3; i++) { pose(elbow, in, 1, 350); pose(elbow, out, 1, 350); }
    pose(both, down, 2, 350);
  } else if (strcmp(move, "namaste") == 0) {
    const char* hands[] = {"left_arm", "right_arm", "left_elbow", "right_elbow"}; const float join[] = {130, 50, 40, 140};
    const char* head[] = {"head"}; const float bow[] = {70}, up[] = {90};
    pose(hands, join, 4, 600);
    pose(head, bow, 1, 600);
    pose(head, up, 1, 600);
    pose(JOINTS, homes, NJOINTS, 350);
  } else if (strcmp(move, "dance") == 0) {
    const char* j[] = {"left_arm", "right_arm", "head"}; const float a[] = {150, 30, 70}, b[] = {30, 150, 110};
    for (int i = 0; i < 3; i++) { pose(j, a, 3, 400); pose(j, b, 3, 400); }
    pose(JOINTS, homes, NJOINTS, 350);
  } else if (strcmp(move, "look_left") == 0) {
    altronJoint("head", 140);
  } else if (strcmp(move, "look_right") == 0) {
    altronJoint("head", 40);
  } else {
    say(String("Altron does not know the move ") + move + ".");
  }
}
