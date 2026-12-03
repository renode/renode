*** Settings ***
Test Template                       Prepare Machine And Execute Command
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+devid\\s+: Show device id
...                                 \\s+deveui64\\s+: Show device eui64
...                                 \\s+reset_cause\\s+: Reset cause commands

@{DEVID}
...                                 Length: 12
...                                 ID: 0x.*

@{RESET_CAUSE}
...                                 reset caused by:
...                                 - pin
...                                 - brownout
...                                 - power-on reset

@{FULL_RESET_CAUSE}
...                                 reset caused by:
...                                 - pin
...                                 - software
...                                 - brownout
...                                 - power-on reset

*** Test Cases ***
Should List HWINFO Commands
                                    hwinfo  ${COMMANDS}  treatAsRegex=true

Should Execute HWINFO DEVID
                                    hwinfo devid  ${DEVID}  treatAsRegex=true

Should Execute HWINFO DEVEUI64
                                    hwinfo deveui64  Not supported by hardware

Should Execute HWINFO RESET_CAUSE
    [Template]                      NONE
    Prepare Machine
    FOR  ${command}  ${expected}  IN
    ...  hwinfo reset_cause  ${RESET_CAUSE}
    ...  kernel reboot  ${BOOT_BANNER}
    ...  hwinfo reset_cause  ${FULL_RESET_CAUSE}
        Should Respond With             ${command}  ${expected}
    END
