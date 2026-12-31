*** Variables ***
${CONTROL_REGISTER_1}               0x0
${INTERRUPT_ENABLE_REGISTER}        0x0C
${STATUS_REGISTER}                  0x10
${COUNTER_REGISTER}                 0x24
${AUTO_RELOAD_REGISTER}             0x2C
${COMPARE_1_REGISTER}               0x34
${COUNTER_ENABLE}                   0x1
${COMPARE_1_INTERRUPT}              0x2

*** Keywords ***
Create Machine
    Execute Command                 mach create
    # A 1 MHz clock makes one counter tick 1 us, so the 16-bit counter wraps every 65.536 ms.
    Execute Command                 machine LoadPlatformDescriptionFromString "timer: Timers.STM32_Timer @ sysbus <0x40000000, +0x400> { frequency: 1000000; initialLimit: 0xFFFF }"
    Execute Command                 timer WriteDoubleWord ${AUTO_RELOAD_REGISTER} 0xFFFF
    Execute Command                 timer WriteDoubleWord ${CONTROL_REGISTER_1} ${COUNTER_ENABLE}

Compare 1 Interrupt Flag Should Be
    [Arguments]                     ${expected}
    ${status}=                      Execute Command  timer ReadDoubleWord ${STATUS_REGISTER}
    ${flag}=                        Evaluate  ${status.strip()} & ${COMPARE_1_INTERRUPT}
    Should Be Equal As Numbers      ${flag}  ${expected}

*** Test Cases ***
Should Not Fire Compare Channel Early After Counter Wrap
    Create Machine

    # Arm channel 1 and disarm it before the match, while the counter is near the top.
    Execute Command                 timer WriteDoubleWord ${COMPARE_1_REGISTER} 0xFF00
    Execute Command                 timer WriteDoubleWord ${INTERRUPT_ENABLE_REGISTER} ${COMPARE_1_INTERRUPT}
    Execute Command                 emulation RunFor "0.061"
    Execute Command                 timer WriteDoubleWord ${INTERRUPT_ENABLE_REGISTER} 0x0

    # Let the counter wrap, then arm channel 1 again for a value well ahead of the counter.
    Execute Command                 emulation RunFor "0.0055"
    Execute Command                 timer WriteDoubleWord ${STATUS_REGISTER} 0x0
    Execute Command                 timer WriteDoubleWord ${COMPARE_1_REGISTER} 0x8000
    Execute Command                 timer WriteDoubleWord ${INTERRUPT_ENABLE_REGISTER} ${COMPARE_1_INTERRUPT}

    # The counter is still below 0x8000, so there is no match yet.
    Execute Command                 emulation RunFor "0.001"
    ${counter}=                     Execute Command  timer ReadDoubleWord ${COUNTER_REGISTER}
    Should Be True                  ${counter.strip()} < 0x8000
    Compare 1 Interrupt Flag Should Be  0

    # The match happens once the counter passes 0x8000.
    Execute Command                 emulation RunFor "0.032"
    ${counter}=                     Execute Command  timer ReadDoubleWord ${COUNTER_REGISTER}
    Should Be True                  ${counter.strip()} > 0x8000
    Compare 1 Interrupt Flag Should Be  ${COMPARE_1_INTERRUPT}
