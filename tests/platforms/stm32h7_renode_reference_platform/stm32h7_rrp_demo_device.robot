*** Settings ***
Test Template                       Prepare Machine And Execute Command
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+list\\s+: List configured devices, with an optional filter
...                                 \\s+init\\s+: Manually initialize a device

@{DEVICE_LIST}
...                                 rcc@58024400
...                                 reset-controller
...                                 gpio@58022800
...                                 gpio@58022400
...                                 gpio@58022000
...                                 gpio@58021c00
...                                 gpio@58021800
...                                 gpio@58021400
...                                 gpio@58021000
...                                 gpio@58020c00
...                                 gpio@58020800
...                                 gpio@58020400
...                                 gpio@58020000
...                                 interrupt-controller@58000000
...                                 rng@48021800
...                                 flash-controller@52002000
...                                 serial@40004400
...                                 can-phy2
...                                 can-phy1
...                                 adc@40022000
...                                 crc@58024c00
...                                 qspi-nor-flash@0
...                                 i2c@40005800
...                                 i2c@40005400
...                                 pwm
...                                 mdio
...                                 ethernet@40028000
...                                 ethernet-phy@0
...                                 can@4000a400
...                                 can@4000a000
...                                 gpio_keys
...                                 leds
...                                 pwmleds
...                                 iis2mdc@1e
...                                 lps25hb@5d
...                                 lsm6dso@6a
...                                 tmp108@48
...                                 veml7700@10

*** Test Cases ***
Should List DEVICE Commands
                                    device  ${COMMANDS}  treatAsRegex=true

Should Execute DEVICE LIST
                                    device list  ${DEVICE_LIST}

Should Execute DEVICE INIT
                                    device init tmp108  Device tmp108 is already initialized
