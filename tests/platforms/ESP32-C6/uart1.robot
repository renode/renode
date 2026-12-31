*** Settings ***
Documentation     UART1 with the ESP-IDF example peripherals/uart/uart_echo (UART driver, RX interrupts, 115200 bauds).
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Test Cases ***
Should Echo On UART1
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/uart_echo.resc
    ${uart0}=    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    ${uart1}=    Create Terminal Tester    sysbus.uart1    defaultPauseEmulation=True
    Wait For Line On Uart    main_task: Returned from app_main()    timeout=2    testerId=${uart0}
    Write Line To Uart    renode on uart1    testerId=${uart1}    waitForEcho=false
    Wait For Prompt On Uart    renode on uart1    timeout=1    testerId=${uart1}

Should Echo A Long Line
    [Documentation]    300 characters: more than the 128-byte RX FIFO, read through RXFIFO_FULL and timeout interrupts.
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/uart_echo.resc
    ${uart0}=    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    ${uart1}=    Create Terminal Tester    sysbus.uart1    defaultPauseEmulation=True
    Wait For Line On Uart    main_task: Returned from app_main()    timeout=2    testerId=${uart0}
    ${long}=    Evaluate    "".join(chr(97 + i % 26) for i in range(300))
    Write Line To Uart    ${long}    testerId=${uart1}    waitForEcho=false
    Wait For Prompt On Uart    ${long}    timeout=2    testerId=${uart1}
