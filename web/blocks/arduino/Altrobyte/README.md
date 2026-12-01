# Altrobyte library for Arduino

Runs the Altrobyte Blocks on the ESP32 brain block from the Arduino IDE. Sketches downloaded from
altrobytelab.com/blocks (menu > Download Arduino sketch) compile with it unchanged.

## Install (once)

1. Arduino IDE > Boards Manager: install **esp32** by Espressif. Board: **ESP32 Dev Module**.
2. Sketch > Include Library > Add .ZIP Library: pick `Altrobyte.zip`.
3. Library Manager: install Adafruit NeoPixel, DHT sensor library (with Adafruit Unified Sensor),
   Adafruit SSD1306 (with Adafruit GFX Library), Adafruit PWM Servo Driver Library.

## Note

Uploading a sketch from the Arduino IDE replaces MicroPython on the brain block, so **Run** on the Blocks page stops
working on that board. To get it back: Blocks page menu > Set up a new brain block.

Messages (`Serial.println` and plugging mistakes) show in the Serial Monitor at 115200 baud.
