# SoulScope

Native macOS telemetry dashboard for the 27 kWh Kia Soul EV (2014). Reads battery and vehicle data through an ELM327 adapter using Bluetooth LE (OBDII, FFF0) or a serial port.

![SoulScope with simulated data](SoulScope-preview.png)

## Run

Install the Xcode command line tools, then run `bash build.sh`. The script builds and signs the app locally in `~/Applications/SoulScope.app`. Open SoulScope, allow Bluetooth access and select **Підключити**. **Симуляція** uses synthetic data.

Enable **Поїздка** before connecting for pedal position and vehicle speed. Grouped polling refreshes the battery overview each cycle and rotates through four additional groups. Actual timing depends on adapter speed. Timed recordings go to `~/SoulScope Logs/`.

SOH and energy are estimates for the original 27 kWh pack. Cell rankings describe measured voltage differences. PID reference: [JejuSoul, Soul EV 27 kWh](https://github.com/JejuSoul/OBD-PIDs-for-HKMC-EVs/tree/master/Soul%20EV%20-%2027kWh).

## Tests

```sh
python3 test.py
swiftc -D TIMER_TEST App.swift Panel.swift BLE.swift Link.swift TimerTest.swift -o /tmp/sstimer
/tmp/sstimer
```
