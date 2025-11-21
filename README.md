# GPU Fan Control Project

This project was created as a hacky way to control fan RPMs for GPUs in machines where no free PWM pins available for fans or where the motherboard doesn't allow for fine-grained control of the RPM (as happens in my Dell Latitude 5820, where the fans would either go full-speed or barely move at all). 

Long-story short: I bought 2x instinct MI50 GPUs as a cheap alternative to expensive Nvidia GPUs for homelab experimentation. These sell cheaply on AliExpress and are intended for servers that have case ventilation (air enters from front and exits from back) but in a workstation like mine, they needed dedicated ventilation. Since my motherboard doesn't allow installation of additional fans, this solution was developed to ventilate them without having the fans always at full load. 

This is published for others who might have similar situations.


## Overview

The project uses PlatformIO and Arduino IDE to control fan RPMs for GPUs. The code reads temperature data from GPUs and adjusts fan speeds based on the temperature when connected via USB to a microcontroller.

## Hardware Setup

- **Microcontroller**: SparkFun Pro Micro 16MHz (ATmega32U4)
- **Fan Control Pins**:
  - PWM Pin 9 (Timer1 OC1A) for Fan 1
  - PWM Pin 10 (Timer1 OC1B) for Fan 2
  - RPM Pin 7 (input) for Fan 1
  - RPM Pin 3 (input) for Fan 2

## Software Configuration

- The code uses Timer1 to generate Fast PWM at ~25kHz (mode 14)
- Pin 9 and 10 are used for PWM control
- Pin 7 and 3 are used for RPM reading

## Usage

To use this project, you need to:
1. Flash the firmware to your microcontroller using PlatformIO
2. Connect the microcontroller via USB to your computer
3. Run the bash script provided by the user to control fan speeds based on GPU temperature

### Example Bash Script

```bash
#!/usr/bin/env bash

SERIAL_PORT="/dev/ttyACM0"

# Curve configuration GPU 1 (pci-1900)

TEMP1_MIN=55
TEMP1_MAX=85
PWM1_MIN=75
PWM1_MAX=255

# Curve configuration GPU 2 (pci-6700)

TEMP2_MIN=55
TEMP2_MAX=85
PWM2_MIN=75
PWM2_MAX=255

compute_pwm() {
  temp=$1
  tmin=$2
  tmax=$3
  pmin=$4
  pmax=$5
  if (( $(echo "$temp < $tmin" | bc -l) )); then
    echo "$pmin"
  elif (( $(echo "$temp > $tmax" | bc -l) )); then
    echo "$pmax"
  else
    scale=$(echo "($temp - $tmin)/($tmax - $tmin)" | bc -l)
    pwm=$(echo "$pmin + ($pmax - $pmin) * $scale" | bc -l)
    echo "${pwm%.*}"
  fi
}

while true; do
  temp1=$(sensors | awk '/amdgpu-pci-1900/,0' | awk '/junction:/ {gsub(/\+|°C/, "", $2); print $2; exit})
  temp2=$(sensors | awk '/amdgpu-pci-b500/,0' | awk '/junction:/ {gsub(/\+|°C/, "", $2); print $2; exit})

  echo "Temperature GPU 1: $temp1"

  echo "Temperature GPU 2: $temp2"


  if [[ $temp1 =~ ^[0-9.]+$ ]] && [[ $temp2 =~ ^[0-9.]+$ ]]; then
    pwm1=$(compute_pwm "$temp1" "$TEMP1_MIN" "$TEMP1_MAX" "$PWM1_MIN" "$PWM1_MAX")
    pwm2=$(compute_pwm "$temp2" "$TEMP2_MIN" "$TEMP2_MAX" "$PWM2_MIN" "$PWM2_MAX")

    echo "PWM GPU 1: $pwm1"
    echo "PWM GPU 2: $pwm2"

    echo "Sending to serial port: $pwm1 $pwm2"

    echo "$pwm1 $pwm2" > "$SERIAL_PORT"
  fi

  sleep 5
done
```

## How It Works

The code reads temperature data from GPUs and adjusts fan speeds based on the temperature when connected via USB to a microcontroller. The PWM control is achieved using Timer1 with Fast PWM mode (mode 14) at ~25kHz.

## Development Notes

- The code uses the `setPWM` function to adjust PWM values
- The `rpmISR` functions are used to calculate RPM based on pulse intervals
- Serial communication is used to receive commands from the computer

## How to Adjust the sample script for Your System

The script provided uses PCI device names (like amdgpu-pci-1900 and amdgpu-pci-b500) to identify GPUs. To adjust this script for your system:

1. Identify your GPU's PCI device name using:
   - `sensors` command
   - `lspci` command

2. Adjust the curve parameters based on your specific hardware:
   - Temperature ranges (TEMP1_MIN/TEMP1_MAX, TEMP2_MIN/TEMP2_MAX)
   - PWM ranges (PWM1_MIN/PWM1_MAX, PWM2_MIN/PWM2_MAX)

3. For example, if your GPU has different temperature characteristics, adjust the curve parameters accordingly.

NOTE: In the sample, the junction temperatures are used because they represent the fastest rising temperature in the GPU when subjected to any workload hence allows for more rapid adjustment of fans.
