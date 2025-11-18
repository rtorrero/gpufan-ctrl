#include <Arduino.h>

const int pwmPin1 = 9;    // Ventilador 1 PWM (Timer1 OC1A)
const int pwmPin2 = 10;   // Ventilador 2 PWM (Timer1 OC1B)
const int rpmPin1 = 7;    // Ventilador 1 RPM (entrada)
const int rpmPin2 = 3;    // Ventilador 2 RPM (entrada)

String input = "";
int pwmValue1 = 80;
int pwmValue2 = 80;

volatile unsigned long lastPulseTime1 = 0;
volatile unsigned long pulseInterval1 = 0;
volatile unsigned long lastPulseTime2 = 0;
volatile unsigned long pulseInterval2 = 0;

void rpmISR1() {
  unsigned long now = micros();
  if (lastPulseTime1 > 0) {
    pulseInterval1 = now - lastPulseTime1;
  }
  lastPulseTime1 = now;
}

void rpmISR2() {
  unsigned long now = micros();
  if (lastPulseTime2 > 0) {
    pulseInterval2 = now - lastPulseTime2;
  }
  lastPulseTime2 = now;
}

void setPWM(uint8_t duty1, uint8_t duty2) {
  OCR1A = map(duty1, 0, 255, 0, ICR1); // Pin 9
  OCR1B = map(duty2, 0, 255, 0, ICR1); // Pin 10
}

void setup() {
  pinMode(pwmPin1, OUTPUT);
  pinMode(pwmPin2, OUTPUT);
  pinMode(rpmPin1, INPUT_PULLUP);
  pinMode(rpmPin2, INPUT_PULLUP);

  attachInterrupt(digitalPinToInterrupt(rpmPin1), rpmISR1, FALLING);
  attachInterrupt(digitalPinToInterrupt(rpmPin2), rpmISR2, FALLING);

  // Configurar Timer1 para Fast PWM a ~25kHz (modo 14)
  TCCR1A = (1 << COM1A1) | (1 << COM1B1) | (1 << WGM11);
  TCCR1B = (1 << WGM13) | (1 << WGM12) | (1 << CS10);
  ICR1 = 640;

  pwmValue1 = 80;
  pwmValue2 = 80;
  setPWM(pwmValue1, pwmValue2);

  Serial.begin(9600);
  // Se elimina el bloqueo de espera a Serial
  Serial.println("PWM listo. Escribe dos valores (0–255) separados por espacio:");
}


void loop() {
  while (Serial.available()) {
    char c = Serial.read();
    if (c == '\n') {
      int spaceIdx = input.indexOf(' ');
      if (spaceIdx > 0) {
        pwmValue1 = input.substring(0, spaceIdx).toInt();
        pwmValue2 = input.substring(spaceIdx + 1).toInt();
        pwmValue1 = constrain(pwmValue1, 0, 255);
        pwmValue2 = constrain(pwmValue2, 0, 255);
        setPWM(pwmValue1, pwmValue2);
        Serial.print("PWM1: "); Serial.print(pwmValue1);
        Serial.print(" | PWM2: "); Serial.println(pwmValue2);
      }
      input = "";
    } else {
      input += c;
    }
  }

  unsigned long now = micros();
  float rpm1 = (pulseInterval1 > 0 && (now - lastPulseTime1 < 1000000)) ? (60000000.0 / (pulseInterval1 * 2)) : 0;
  float rpm2 = (pulseInterval2 > 0 && (now - lastPulseTime2 < 1000000)) ? (60000000.0 / (pulseInterval2 * 2)) : 0;

  Serial.print("RPM1: "); Serial.print(rpm1);
  Serial.print(" | RPM2: "); Serial.println(rpm2);

  delay(500);
}
