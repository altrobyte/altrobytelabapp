// Altrobyte Blocks library for Arduino (ESP32 brain block), 28 Nov 2026.
// The Arduino twin of runtime/altrobyte.py: every block on altrobytelab.com/blocks is one call here, with the same
// ports, colours and messages. Sketches from the Blocks page use it as  #include <Altrobyte.h>  and  ab.led(P3, HIGH);
// Ports: each is one 4-pin connector (GND, 5V, SIG1, SIG2). Change the pin map here and in the hardware spec together.
#pragma once
#include <Arduino.h>

#define ALTROBYTE_VERSION "1.0"

// the brain block's ports
const int P1 = 1, P2 = 2, P3 = 3, P4 = 4, P5 = 5, P6 = 6;

class Altrobyte {
 public:
  void begin();                                   // call first in setup(): Serial at 115200, everything off

  // sensors
  bool button(int port);                          // true while pressed
  int knob(int port);                             // 0-100, P1-P4
  int light(int port);                            // 0-100, P1-P4
  int soil(int port);                             // 0 dry - 100 wet, P1-P4
  bool motion(int port);
  bool line(int port, const char* side);          // "left" or "right": true over black
  int distance(int port);                         // cm, 400 when nothing is in range
  int temperature(int port);                      // °C (DHT11)
  int humidity(int port);                         // % (DHT11)

  // lights and sound
  void led(int port, int state);                  // HIGH or LOW
  void relay(int port, int state);
  void rgb(int port, const char* colour);         // "red", "green", "blue", "yellow", "white", "purple", "orange", "off"
  void traffic(int port, const char* show);       // "red", "yellow", "green", "off"
  void buzzer(int port, int state);
  void beep(int port, const char* tone, unsigned long ms);   // tone "low", "mid", "high"
  void screen(int line, const String& text);      // line 1-4, the screen block on P6
  void screenClear();

  // motion
  void servo(int port, float angle);              // 0-180
  void motor(int port, float speed);              // -100 backwards .. 100 forwards

  // robot car
  void carSetup(const char* kind, int left, int right);   // kind "servo" or "motor"
  void car(const char* direction, float speed = 60);      // "forward", "backward", "left", "right"
  void carStop();

  // Altron, the humanoid (its servo board on P6)
  void altron(const char* move);                  // "wave", "namaste", "dance", "look_left", "look_right", "home"
  void altronJoint(const char* joint, float angle);

 private:
  bool ok(int port);
  bool canWrite(int port, const char* what);
  int pin(int port, int n = 0);
  int percent(int port, const char* what);
  void pwm(int pin, uint32_t freq, uint32_t duty);
  void servoUs(int port, float us, const char* what);
  void wheels(float left, float right);
  void pose(const char* joints[], const float angles[], int n, unsigned long pause);
  void say(const String& msg);
  bool climate(int port);
};

extern Altrobyte ab;
