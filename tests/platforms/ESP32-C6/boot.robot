*** Settings ***
Documentation     ESP-IDF hello_world boots without the second-stage bootloader and prints on UART0.
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Variables ***
${UART}           sysbus.uart0

*** Test Cases ***
Should Print Hello World
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/hello_world.resc
    Create Terminal Tester    ${UART}    defaultPauseEmulation=True
    Wait For Line On Uart    main_task: Calling app_main()    timeout=2
    Wait For Line On Uart    Hello world!    timeout=2
    Wait For Line On Uart    This is esp32c6 chip    timeout=2
    # vTaskDelay(1000): one line per second of virtual time
    Wait For Line On Uart    Restarting in 10 seconds...    timeout=2
    Wait For Line On Uart    Restarting in 9 seconds...    timeout=1.5
