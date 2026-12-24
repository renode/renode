*** Settings ***
Documentation     ESP32-C6-DevKitC-1 board: BOOT button on GPIO9 (tests/fw/button_check), 8 MB flash.
Test Setup        Start
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Variables ***
${BUTTON}         sysbus.gpio.boot_button

*** Keywords ***
Start
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/devkitc1_button.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    BUTTON ready level=1    timeout=3

*** Test Cases ***
Should Report Button Edges
    Execute Command    ${BUTTON} Press
    Wait For Line On Uart    BUTTON down 1    timeout=0.1
    Execute Command    ${BUTTON} Release
    Wait For Line On Uart    BUTTON up 1    timeout=0.1

Should Catch A Short Press
    [Documentation]    10 ms press, caught by the edge interrupt.
    Execute Command    ${BUTTON} Press
    Execute Command    emulation RunFor "0.01"
    Execute Command    ${BUTTON} Release
    Wait For Line On Uart    BUTTON down 1    timeout=0.1
    Wait For Line On Uart    BUTTON up 1    timeout=0.1

Should Have 8 MB Flash
    [Documentation]    ESP-IDF reads the size from the JEDEC ID (capacity 0x17 = 8 MB).
    [Setup]    NONE
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/devkitc1_button.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    spi_flash: Detected size(8192k)    timeout=2
