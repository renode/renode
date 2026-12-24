*** Settings ***
Documentation     Watchdogs (TIMG0 = task WDT, TIMG1 = interrupt WDT) and restarts, firmware tests/fw/wdt_check.
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      180 seconds

*** Variables ***

*** Keywords ***
Start
    [Arguments]    ${script}
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/${script}
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True

*** Test Cases ***
Should Print Early Boot Logs
    [Documentation]    ROM printf goes to the UART: the cpu_start banner is visible.
    Start    wdt_check.resc
    Wait For Line On Uart    cpu_start: Unicore app    timeout=1
    Wait For Line On Uart    app_init: Project name:\\s+wdt_check    timeout=1    treatAsRegex=true
    Should Not Be On Uart    invalid RTC_XTAL_FREQ_REG    timeout=0.5

Should Trigger Task And Interrupt Watchdogs
    [Documentation]    Stuck task -> TWDT (3 s) -> panic -> restart. Reset reasons (esp_reset_reason): 1 POWERON,
    ...                6 TASK_WDT, 5 INT_WDT (hint kept in LP_AON STORE6 across the software reset).
    ...                Stuck task -> TWDT (3 s) -> panic -> restart.
    ...                IWDT: armed at 5 s by esp_int_wdt_init, then set to 300 ms by the tick hook
    ...                (esp_system/int_wdt.c). Both timeouts are checked.
    Start    wdt_check.resc
    Wait For Line On Uart    WDT boot 1 reason=1    timeout=2
    Wait For Line On Uart    task_wdt: Task watchdog got triggered    timeout=4
    Wait For Line On Uart    task_wdt:\\s+- main \\(CPU 0\\)    timeout=1    treatAsRegex=true
    Wait For Line On Uart    WDT boot 2 reason=6    timeout=3
    Wait For Line On Uart    WDT test IWDT: interrupts off    timeout=1
    Should Not Be On Uart    Interrupt wdt timeout on CPU0    timeout=4.8
    Wait For Line On Uart    Interrupt wdt timeout on CPU0    timeout=0.4
    Wait For Line On Uart    WDT boot 3 reason=5    timeout=3
    Wait For Line On Uart    WDT test IWDT after ticks: interrupts off    timeout=1
    Should Not Be On Uart    Interrupt wdt timeout on CPU0    timeout=0.25
    Wait For Line On Uart    Interrupt wdt timeout on CPU0    timeout=0.15
    Wait For Line On Uart    WDT boot 4 reason=5    timeout=3
    Wait For Line On Uart    WDT tests done    timeout=1

Should Restart On esp_restart
    [Documentation]    hello_world calls esp_restart() after 10 s.
    Start    hello_world.resc
    Wait For Line On Uart    Hello world!    timeout=2
    Wait For Line On Uart    Restarting now.    timeout=12
    Wait For Line On Uart    Hello world!    timeout=2
