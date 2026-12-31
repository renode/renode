*** Settings ***
Documentation     Light and deep sleep with LP timer wake-up (PMU + LP_TIMER), tests/fw/sleep_check.
Library           String
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Test Cases ***
Should Sleep And Wake Up On The Timer
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/sleep_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    # esp_reset_reason: 1 POWERON, 8 DEEPSLEEP; esp_sleep_get_wakeup_cause: 0 UNDEFINED, 4 TIMER
    Wait For Line On Uart    SLEEP boot=1 reason=1 cause=0    timeout=2
    ${l}=    Wait For Line On Uart    SLEEP light woke=ESP_OK cause=4    timeout=0.7
    ${ms}=    Get Regexp Matches    ${l.Line}    elapsed_ms=([0-9]+)    1
    Should Be True    480 <= int(${ms}[0]) <= 520    light sleep lasted ${ms}[0] ms
    Wait For Line On Uart    SLEEP deep sleep 1 s    timeout=0.1
    # RTC_DATA_ATTR counter kept: the bootloader does not reload RTC memory after a deep sleep reset
    Should Not Be On Uart    SLEEP boot=2    timeout=0.9
    Wait For Line On Uart    SLEEP boot=2 reason=8 cause=4    timeout=0.4
    Wait For Line On Uart    SLEEP tests done    timeout=0.5
    ${sleeps}=    Execute Command    sysbus.pmu Sleeps
    Should Be Equal As Integers    ${sleeps.strip()}    2
