*** Settings ***
Documentation     Internal temperature sensor with the ESP-IDF example temperature_sensor/temp_sensor (1 reading per second).
Library           String
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Keywords ***
Reading
    ${l}=    Wait For Line On Uart    Temperature value    timeout=1.2
    ${m}=    Get Regexp Matches    ${l.Line}    Temperature value (-?[0-9.]+)    1
    ${t}=    Convert To Number    ${m}[0]
    RETURN    ${t}

*** Test Cases ***
Should Follow The Die Temperature
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/temp_sensor.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    Read temperature    timeout=2
    ${t}=    Reading
    Should Be True    abs(${t} - 25) <= 0.5    default 25 degrees: ${t}
    Execute Command    sysbus.apb_saradc Temperature 41.3
    ${t}=    Reading
    Should Be True    abs(${t} - 41.3) <= 0.5    41.3 degrees: ${t}
    Execute Command    sysbus.apb_saradc Temperature -5
    ${t}=    Reading
    Should Be True    abs(${t} + 5) <= 0.5    -5 degrees: ${t}
