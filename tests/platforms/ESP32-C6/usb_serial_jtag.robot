*** Settings ***
Documentation     USB Serial/JTAG with a simulated USB host: ESP-IDF secondary console and the usb_serial_jtag_echo example.
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Variables ***
${USJ}            sysbus.usb_serial_jtag

*** Keywords ***
Start
    [Arguments]    ${script}
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/${script}

*** Test Cases ***
Should Print Console On USB Serial JTAG
    [Documentation]    hello_world: the default sdkconfig mirrors the console on USB Serial/JTAG.
    Start    hello_world.resc
    ${usj}=    Create Terminal Tester    ${USJ}    defaultPauseEmulation=True
    Wait For Line On Uart    Hello world!    timeout=2    testerId=${usj}
    Wait For Line On Uart    Restarting in 9 seconds...    timeout=2    testerId=${usj}

Should Echo Characters
    Start    usb_serial_jtag_echo.resc
    ${uart}=    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    ${usj}=    Create Terminal Tester    ${USJ}    defaultPauseEmulation=True
    Wait For Line On Uart    USB_SERIAL_JTAG init done    timeout=2    testerId=${uart}
    Write Line To Uart    renode    testerId=${usj}    waitForEcho=false
    Wait For Prompt On Uart    renode    timeout=1    testerId=${usj}
    Wait For Line On Uart    72 65 6e 6f 64 65    timeout=1    testerId=${uart}

Should Not Block Without USB Host
    [Documentation]    No host: no SOF, the IN FIFO fills up; ESP-IDF drops the console data and keeps running.
    Start    hello_world.resc
    Execute Command    ${USJ} HostConnected false
    ${uart}=    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    Restarting in 8 seconds...    timeout=4    testerId=${uart}
