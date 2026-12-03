*** Settings ***
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+read\\s+: Read current value
...                                 \\s+dump\\s+: Enable value dumping

*** Test Cases ***
Should List POT Commands
    Prepare Machine
    Should Respond With             pot
    ...                             ${COMMANDS}  treatAsRegex=true
    Provides                        MachineBooted

Should Execute POT READ
    Requires                        MachineBooted
    Should Respond With             pot read
    ...                             Potentiometer (adc@40022000) value: 0mv (raw 0)
    Execute Command                 adcM1S2.potentiometer Percentage 10
    Should Respond With             pot read  Potentiometer (adc@40022000) value: 330mv (raw 410)

Should Execute POT DUMP
    Requires                        MachineBooted
    Should Respond With             pot dump on
    ...                             <inf> pot: raw = 0, mV = 0
    Execute Command                 adcM1S2.potentiometer Percentage 50
    Wait For Line On Uart           <inf> pot: raw = 2048, mV = 1650
    Should Not Respond With         pot dump off
    ...                             <inf> pot: raw = 2048, mV = 1650
