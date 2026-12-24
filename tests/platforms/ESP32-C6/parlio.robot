*** Settings ***
Documentation     PARL_IO with tests/fw/parlio_check: TX looped back to RX on the same pins (GPIO 0..7, clock GPIO 10),
...               512 bytes at 1 MHz on 8 then 4 data lines, soft delimiter on RX.
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Keywords ***
Transfer Should Take
    [Arguments]    ${lines}    ${min}    ${max}
    ${l}=    Wait For Line On Uart    PARLIO ${lines} lines: tx done=1 time=(\\d+) us    treatAsRegex=true    timeout=3
    ${t}=    Evaluate    int(__import__("re").search(r"time=([0-9]+)", str($l)).group(1))
    Should Be True    ${min} <= ${t} <= ${max}    ${t} us
    Wait For Line On Uart    PARLIO ${lines} lines: rx done=1 bytes=512 errors=0    timeout=3

*** Test Cases ***
Should Loop Back TX To RX
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/parlio_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    # 512 bytes * 8 bits / lines at 1 MHz, plus the driver time
    Transfer Should Take    8    512    700
    Transfer Should Take    4    1024    1250
    Wait For Line On Uart    PARLIO done    timeout=3
    ${n}=    Execute Command    sysbus.parl_io TxTransactions
    Should Be Equal As Integers    ${n.strip()}    2
