*** Settings ***
Documentation     eFuse (tests/fw/efuse_check): factory MAC, chip revision, user block programming.
Test Setup        Start
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Variables ***
${EFUSE}          sysbus.efuse

*** Keywords ***
Start
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/efuse_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True

*** Test Cases ***
Should Read Default MAC And Revision
    [Documentation]    BT MAC = base MAC + 2 (ESP-IDF esp_read_mac).
    Wait For Line On Uart    efuse_init: Chip rev:\\s+v0.1    timeout=2    treatAsRegex=true
    Wait For Line On Uart    EFUSE mac=40:4c:ca:12:34:56 bt=40:4c:ca:12:34:58    timeout=1
    Wait For Line On Uart    EFUSE rev=1    timeout=1

Should Use MAC Set From The Monitor
    Execute Command    ${EFUSE} MacAddress "54:32:04:AA:BB:CC"
    Execute Command    ${EFUSE} ChipRevision 2
    Wait For Line On Uart    EFUSE mac=54:32:04:aa:bb:cc bt=54:32:04:aa:bb:ce    timeout=2
    Wait For Line On Uart    EFUSE rev=2    timeout=1

Should Keep Burned User eFuse After Restart
    Wait For Line On Uart    EFUSE burn ESP_OK    timeout=2
    Wait For Line On Uart    EFUSE user=0xc0ffee42 kept    timeout=3
    ${w}=    Execute Command    ${EFUSE} GetWord 3 0
    Should Contain    ${w}    0xC0FFEE42
