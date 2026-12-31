*** Settings ***
Documentation     Reset reasons (LP_CLKRST + ESP-IDF hint in LP_AON) and the RTC watchdog (LP_WDT), tests/fw/reset_check.
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Keywords ***
Start
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/reset_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True

*** Test Cases ***
Should Disable The Bootloader RTC Watchdog
    [Documentation]    The bootloader arms the RTC WDT (9 s); ESP-IDF startup disables it: no reset after 10 s.
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/hello_world.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    Hello world!    timeout=2
    Should Not Be On Uart    ESP-ROM    timeout=9.5
    ${state}=    Execute Command    sysbus.lp_wdt WatchdogState
    Should Contain    ${state}    EN=False

Should Report Reset Reasons
    Start
    Wait For Line On Uart    RESET boot=1 reason=POWERON    timeout=2
    Wait For Line On Uart    RWDT slow_hz=136000    timeout=1
    Wait For Line On Uart    RWDT fed for 1 s, stop feeding    timeout=1.5
    # stage 0 = 500 ms without feeding
    Should Not Be On Uart    RESET boot=2    timeout=0.45
    Wait For Line On Uart    RESET boot=2 reason=WDT    timeout=0.3
    Wait For Line On Uart    RESET boot=3 reason=SW    timeout=2
    Wait For Line On Uart    RESET boot=4 reason=PANIC    timeout=2
    Wait For Line On Uart    RESET tests done    timeout=1

Should Report Power On After EN Reset
    Start
    Wait For Line On Uart    RESET boot=1 reason=POWERON    timeout=2
    Execute Command    machine Reset
    Wait For Line On Uart    RESET boot=2 reason=POWERON    timeout=2
