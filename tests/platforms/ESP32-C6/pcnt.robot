*** Settings ***
Documentation     Pulse counter with the ESP-IDF example pcnt/rotary_encoder, EC11 quadrature signals on GPIO0 (A) and GPIO2 (B).
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Keywords ***
Set Pins
    [Arguments]    ${a}    ${b}
    Execute Command    sysbus.gpio OnGPIO 0 ${a}
    Execute Command    sysbus.gpio OnGPIO 2 ${b}

Turn Clockwise
    [Arguments]    ${detents}
    # A falls first: 4 counts up per detent
    FOR    ${i}    IN RANGE    ${detents}
        Set Pins    false    true
        Set Pins    false    false
        Set Pins    true    false
        Set Pins    true    true
    END

Turn Counterclockwise
    [Arguments]    ${detents}
    FOR    ${i}    IN RANGE    ${detents}
        Set Pins    true    false
        Set Pins    false    false
        Set Pins    false    true
        Set Pins    true    true
    END

*** Test Cases ***
Should Count Encoder Steps And Report Watch Points
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/rotary_encoder.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    start pcnt unit    timeout=2
    Wait For Line On Uart    Pulse count: 0    timeout=2
    Turn Clockwise    13
    Wait For Line On Uart    Watch point event, count: 50    timeout=1
    Wait For Line On Uart    Pulse count: 52    timeout=2
    # Watch points crossed before the interrupt is served are reported together, in event bit order
    Turn Counterclockwise    13
    Wait For Line On Uart    Watch point event, count: 0    timeout=1
    Turn Counterclockwise    17
    Wait For Line On Uart    Watch point event, count: -50    timeout=1
    Wait For Line On Uart    Pulse count: -68    timeout=2
    Turn Counterclockwise    9
    # -68 - 36: cleared at the low limit -100, then 4 more steps
    Wait For Line On Uart    Watch point event, count: -100    timeout=1
    Wait For Line On Uart    Pulse count: -4    timeout=2
