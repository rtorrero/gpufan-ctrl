#!/usr/bin/env bash
#
# microfan.sh - Host-side GPU fan controller for the gpufan-ctrl microcontroller.
#
# Reads per-GPU temperatures (amdgpu via sysfs hwmon, nvidia via nvidia-smi),
# maps them to PWM values through a linear curve and sends one line with all
# channel PWM values ("pwm1 pwm2 ...") over the serial port.
#
# All hardware specifics live in the config file (default /etc/microfan.conf,
# overridable as first argument). Nothing is hardcoded here.

set -u

CONFIG_FILE="${1:-/etc/microfan.conf}"

if [[ ! -r "$CONFIG_FILE" ]]; then
  echo "ERROR: config file not readable: $CONFIG_FILE" >&2
  exit 1
fi

# shellcheck source=/etc/microfan.conf
source "$CONFIG_FILE"

: "${SERIAL_PORT:?SERIAL_PORT must be set in $CONFIG_FILE}"
: "${CHANNELS:?CHANNELS must be set in $CONFIG_FILE}"
INTERVAL="${INTERVAL:-5}"
FAILSAFE_PWM="${FAILSAFE_PWM:-255}"
# COUPLE_PWM=max: drive every channel at the highest PWM computed across all
# channels. Use when the fans share airflow over all GPUs (e.g. front/back
# pair in the same duct) so one hot GPU raises them all.
COUPLE_PWM="${COUPLE_PWM:-none}"

# --- temperature backends ---------------------------------------------------
# Each backend takes (pci_address, sensor_label) and prints an integer/float
# temperature in Celsius, or prints nothing on failure.

get_temp_amdgpu() {
  local pci="$1" sensor="$2" hwmon dev label i
  for hwmon in /sys/class/hwmon/hwmon*; do
    [[ "$(cat "$hwmon/name" 2>/dev/null)" == "amdgpu" ]] || continue
    dev="$(readlink -f "$hwmon/device")"
    [[ "${dev##*/}" == "$pci" ]] || continue
    for label in "$hwmon"/temp*_label; do
      [[ -e "$label" ]] || break
      if [[ "$(cat "$label")" == "$sensor" ]]; then
        i="${label%_label}_input"
        awk '{ printf "%.1f", $1 / 1000 }' "$i" 2>/dev/null
        return
      fi
    done
  done
}

get_temp_nvidia() {
  local pci="$1" sensor="${2:-gpu}" query
  command -v nvidia-smi >/dev/null || return
  case "$sensor" in
    gpu) query="temperature.gpu" ;;
    memory) query="temperature.memory" ;;
    *) return ;;
  esac
  nvidia-smi --query-gpu="$query" --format=csv,noheader,nounits -i "$pci" 2>/dev/null \
    | grep -E '^[0-9.]+$'
}

# --- curve ------------------------------------------------------------------

compute_pwm() {
  awk -v t="$1" -v tmin="$2" -v tmax="$3" -v pmin="$4" -v pmax="$5" 'BEGIN {
    if (t <= tmin)      p = pmin
    else if (t >= tmax) p = pmax
    else                p = pmin + (pmax - pmin) * (t - tmin) / (tmax - tmin)
    printf "%d", p
  }'
}

# --- serial -----------------------------------------------------------------

open_serial() {
  local port
  port="$(readlink -f "$SERIAL_PORT")"
  if [[ -c "$port" ]] && exec 3>"$port"; then
    return 0
  fi
  return 1
}

send_line() {
  if ! { echo "$1" >&3; } 2>/dev/null; then
    echo "WARN: serial write failed, reopening $SERIAL_PORT" >&2
    exec 3>&- 2>/dev/null
    open_serial || return 1
    echo "$1" >&3
  fi
}

# --- main loop ----------------------------------------------------------------

until open_serial; do
  echo "WARN: serial port $SERIAL_PORT not available, retrying in ${INTERVAL}s" >&2
  sleep "$INTERVAL"
done

echo "microfan: config=$CONFIG_FILE port=$SERIAL_PORT channels=$CHANNELS interval=${INTERVAL}s"

while true; do
  line=""
  status=""
  pwm_max=0

  for ch in $CHANNELS; do
    driver_var="CH${ch}_DRIVER";   driver="${!driver_var:-}"
    pci_var="CH${ch}_PCI";         pci="${!pci_var:-}"
    sensor_var="CH${ch}_SENSOR";   sensor="${!sensor_var:-}"
    tmin_var="CH${ch}_TEMP_MIN";   tmin="${!tmin_var:-55}"
    tmax_var="CH${ch}_TEMP_MAX";   tmax="${!tmax_var:-85}"
    pmin_var="CH${ch}_PWM_MIN";    pmin="${!pmin_var:-75}"
    pmax_var="CH${ch}_PWM_MAX";    pmax="${!pmax_var:-255}"
    en_var="CH${ch}_ENABLED";      enabled="${!en_var:-1}"
    idle_var="CH${ch}_IDLE_PWM";   idle="${!idle_var:-$pmin}"

    if [[ "$enabled" != "1" ]]; then
      pwm="$idle"
      status+="ch${ch}[disabled pwm=$pwm] "
    else
      temp="$("get_temp_${driver}" "$pci" "$sensor")"
      if [[ "$temp" =~ ^[0-9.]+$ ]]; then
        pwm="$(compute_pwm "$temp" "$tmin" "$tmax" "$pmin" "$pmax")"
        status+="ch${ch}[$driver $pci ${temp}C pwm=$pwm] "
      else
        # Fail safe: never leave a fan uncontrolled because a read failed.
        pwm="$FAILSAFE_PWM"
        status+="ch${ch}[$driver $pci READ-FAILED pwm=$pwm] "
      fi
    fi
    line+="$pwm "
    [ "$pwm" -gt "$pwm_max" ] && pwm_max="$pwm"
  done

  if [[ "$COUPLE_PWM" == "max" ]]; then
    line=""
    for ch in $CHANNELS; do line+="$pwm_max "; done
    status+="(coupled pwm=$pwm_max) "
  fi

  echo "$status"
  send_line "${line% }" || echo "ERROR: could not send '$line' to serial" >&2

  sleep "$INTERVAL"
done
