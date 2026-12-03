*** Settings ***
Test Template                       Prepare Machine And Execute Command
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+get\\s+: Get sensor data.
...                                 \\s+attr_set\\s+: Set the sensor's channel attribute.
...                                 \\s+attr_get\\s+: Get the sensor's channel attribute.
...                                 \\s+info\\s+: Get sensor info, such as vendor and model name, for all sensors.
...                                 \\s+trig\\s+: Get or set the trigger type on a sensor.

@{GET}
...                                 \\s+iis2mdc@1e
...                                 \\s+lps25hb@5d
...                                 \\s+lsm6dso@6a
...                                 \\s+tmp108@48
...                                 \\s+veml7700@10

@{GET_LPS25HB}
...                                 channel type=13\\(ambient_temp\\) index=0 shift=6 num_samples=1 value=\\d+ns \\(42.500000\\)
...                                 channel type=14\\(press\\) index=0 shift=6 num_samples=1 value=\\d+ns \\(0.000000\\)

@{INFO}
...                                 device name: iis2mdc@1e, vendor: STMicroelectronics, model: iis2mdc, friendly name: Magnetometer
...                                 device name: lps25hb@5d, vendor: STMicroelectronics, model: lps25hb-press, friendly name: Barometer
...                                 device name: lsm6dso@6a, vendor: STMicroelectronics, model: lsm6dso, friendly name: Accelerometer + Gyroscope
...                                 device name: tmp108@48, vendor: Texas Instruments, model: tmp108, friendly name: Temperature sensor
...                                 device name: veml7700@10, vendor: Vishay Intertechnology, Inc, model: veml7700, friendly name: Light intensity sensor

*** Test Cases ***
Should List SENSOR Commands
                                    sensor  ${COMMANDS}  treatAsRegex=true

Should Execute SENSOR GET
                                    sensor get  ${GET}  treatAsRegex=true

Should Get Channels From Sensor
                                    sensor get lps25hb@5d  ${GET_LPS25HB}  treatAsRegex=true

Should Execute SENSOR INFO
                                    sensor info  ${INFO}
