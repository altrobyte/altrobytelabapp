// Blink the LED block on P3: the first ready-made project on altrobytelab.com/blocks.
#include <Altrobyte.h>

void setup() {
  ab.begin();
}

void loop() {
  ab.led(P3, HIGH);
  delay(500);
  ab.led(P3, LOW);
  delay(500);
}
