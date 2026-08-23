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
3. Install the host-side controller from [`host/`](host/) to drive fan speeds from GPU temperatures

### Host-side controller

The [`host/microfan.sh`](host/microfan.sh) script reads GPU temperatures and sends
PWM values over the serial port. All hardware specifics (serial port, channels,
GPU addresses, curves) live in a config file — nothing is hardcoded.

Supported temperature backends, selectable per channel:

- **amdgpu**: read directly from sysfs hwmon (`edge`, `junction` or `mem` sensor),
  matched by PCI address so it is immune to `sensors` naming changes
- **nvidia**: read via `nvidia-smi` (`gpu` or `memory` sensor), matched by PCI address

Install:

```bash
sudo install -m 755 host/microfan.sh /usr/local/bin/microfan.sh
sudo install -m 644 host/microfan.conf.example /etc/microfan.conf   # then edit
sudo install -m 644 host/gpu-fan.service /etc/systemd/system/gpu-fan.service
sudo systemctl daemon-reload && sudo systemctl enable --now gpu-fan.service
```

Configuration (see [`host/microfan.conf.example`](host/microfan.conf.example)) declares
each firmware PWM channel with its temperature source and fan curve:

```bash
CHANNELS="1 2"

CH1_DRIVER=amdgpu          # amdgpu | nvidia
CH1_PCI=0000:ef:00.0       # from lspci -D
CH1_SENSOR=junction        # amdgpu: edge|junction|mem  nvidia: gpu|memory
CH1_TEMP_MIN=55            # curve start (C)
CH1_TEMP_MAX=85            # curve end (C)
CH1_PWM_MIN=75             # PWM at/below TEMP_MIN
CH1_PWM_MAX=255            # PWM at/above TEMP_MAX
```

Safety behavior:

- If an enabled channel's temperature cannot be read, its fan is driven at
  `FAILSAFE_PWM` (default 255) instead of being left uncontrolled.
- A channel can be declared but disabled (`CHx_ENABLED=0`), sending a fixed
  `CHx_IDLE_PWM` — useful while a GPU's driver is not installed yet.

## How It Works

The code reads temperature data from GPUs and adjusts fan speeds based on the temperature when connected via USB to a microcontroller. The PWM control is achieved using Timer1 with Fast PWM mode (mode 14) at ~25kHz.

## Development Notes

- The code uses the `setPWM` function to adjust PWM values
- The `rpmISR` functions are used to calculate RPM based on pulse intervals
- Serial communication is used to receive commands from the computer

## How to Adjust the Configuration for Your System

1. Identify each GPU's PCI address with `lspci -D` (e.g. `0000:ef:00.0`).

2. Adjust the per-channel curve parameters (`CHx_TEMP_MIN`/`CHx_TEMP_MAX`,
   `CHx_PWM_MIN`/`CHx_PWM_MAX`) based on your specific hardware.

3. Make sure the channel order in `CHANNELS` matches which physical fan cools
   which GPU (channel 1 = firmware Fan 1 on pin 9, channel 2 = Fan 2 on pin 10).

NOTE: For AMD GPUs, prefer the `junction` sensor: it is the fastest-rising
temperature under load, which allows more rapid fan adjustment. NVIDIA boards
like the Tesla V100 only expose the core temperature through `nvidia-smi`, so
consider a more conservative `TEMP_MAX` there.
