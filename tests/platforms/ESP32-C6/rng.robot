*** Settings ***
Documentation     Hardware RNG (LP_PERI RNG_DATA) with tests/fw/rng_check.
Library           String
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Keywords ***
Start With Seed
    [Arguments]    ${seed}
    Execute Command    emulation SetSeed ${seed}
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/rng_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    ${l}=    Wait For Line On Uart    RNG first=    timeout=2
    ${first}=    Get Regexp Matches    ${l.Line}    first=([0-9a-f]{8})    1
    RETURN    ${first}[0]

*** Test Cases ***
Should Return Distinct Non Zero Values
    Start With Seed    1
    Wait For Line On Uart    RNG distinct=8 zero=0    timeout=1
    Wait For Line On Uart    RNG bytes=[0-9a-f]{32}    timeout=1    treatAsRegex=true

Should Repeat With The Same Seed
    ${a}=    Start With Seed    42
    Set Suite Variable    ${FIRST_42}    ${a}

Should Give The Same Values Again
    ${b}=    Start With Seed    42
    Should Be Equal    ${b}    ${FIRST_42}

Should Differ With Another Seed
    ${c}=    Start With Seed    43
    Should Not Be Equal    ${c}    ${FIRST_42}
