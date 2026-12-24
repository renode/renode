*** Settings ***
Documentation     MCPWM with the ESP-IDF example mcpwm/mcpwm_servo_control: 50 Hz, pulse 500 us + 2000 us * (angle + 90) / 180.
Library           String
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Keywords ***
Pulse Width Should Be
    [Arguments]    ${us}
    ${w}=    Execute Command    sysbus.mcpwm PulseWidth 0 0
    Should Be True    abs(${w.strip()} - ${us}) < 0.5    pulse ${w.strip()} us, expected ${us}

*** Test Cases ***
Should Drive The Servo Pulse
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/mcpwm_servo_control.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    # The compare value of an angle is set after its line: checked at the next line
    Wait For Line On Uart    Angle of rotation: 2    timeout=3
    ${f}=    Execute Command    sysbus.mcpwm Frequency 0
    Should Be True    abs(${f.strip()} - 50) < 0.01    frequency ${f.strip()}
    Pulse Width Should Be    1500
    Wait For Line On Uart    Angle of rotation: 12    timeout=3
    Pulse Width Should Be    1611
    Wait For Line On Uart    Angle of rotation: 60    timeout=12
    Pulse Width Should Be    2144
    ${d}=    Execute Command    sysbus.mcpwm Duty 0 0
    Should Be True    abs(${d.strip()} - 10.72) < 0.01    duty ${d.strip()}
