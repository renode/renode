*** Settings ***
Documentation     NVS: flash write (SPI1), MMU, flash kept across restarts (tests/fw/nvs_check).
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Test Cases ***
Should Keep NVS Counter Across Restarts
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/nvs_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    NVS init ESP_OK    timeout=2
    Wait For Line On Uart    NVS boots=1    timeout=1
    Wait For Line On Uart    NVS boots=2    timeout=3
    Wait For Line On Uart    NVS boots=3    timeout=3
    Wait For Line On Uart    NVS test done    timeout=1
