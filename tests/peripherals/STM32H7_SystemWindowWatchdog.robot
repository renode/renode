*** Variables ***
${WWDG_CR}                          0x40002C00
${WDGA}                             0x80
# With a 1 MHz APB clock and the default prescaler the counter decrements every 4.096 ms
${PLATFORM}                         "wwdg: Timers.STM32H7_SystemWindowWatchdog @ sysbus <${WWDG_CR}, +0x400> { apbFrequency: 1000000 }"

*** Keywords ***
Create Machine
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString ${PLATFORM}
    Create Log Tester               0

Enable Watchdog
    Execute Command                 sysbus WriteDoubleWord ${WWDG_CR} 0xFF

Refresh Watchdog
    # Write only the counter and leave WDGA cleared, like HAL_WWDG_Refresh does
    Execute Command                 sysbus WriteDoubleWord ${WWDG_CR} 0x7F

Watchdog Activation Bit Should Be
    [Arguments]                     ${expected}
    ${cr}=                          Execute Command  sysbus ReadDoubleWord ${WWDG_CR}
    ${wdga}=                        Evaluate  int("${cr.strip()}", 0) & ${WDGA}
    Should Be Equal As Integers     ${wdga}  ${expected}

*** Test Cases ***
Should Not Reset Machine When Not Enabled
    Create Machine

    Refresh Watchdog
    Watchdog Activation Bit Should Be  0

    Should Not Be In Log            Reset triggered  timeout=0.5

Should Stay Enabled After Refresh
    Create Machine

    Enable Watchdog
    FOR  ${_}  IN RANGE  5
        Execute Command             emulation RunFor "0.1"
        Refresh Watchdog
        Watchdog Activation Bit Should Be  ${WDGA}
    END
    Should Not Be In Log            Reset triggered

    Execute Command                 machine Reset
    Watchdog Activation Bit Should Be  0

Should Reset Machine When Refreshing Stops
    Create Machine

    Enable Watchdog
    Execute Command                 emulation RunFor "0.1"
    Refresh Watchdog

    Wait For Log Entry              Reset triggered  timeout=0.3
