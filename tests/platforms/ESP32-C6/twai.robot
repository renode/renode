*** Settings ***
Documentation     TWAI (CAN) with the ESP-IDF examples twai_self_test and twai_network (3 nodes on a Renode CAN hub).
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      240 seconds

*** Test Cases ***
Should Receive Its Own Frames In Self Test Mode
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/twai_self_test.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    Driver installed    timeout=2
    FOR    ${iter}    IN RANGE    3
        Wait For Line On Uart    Driver started    timeout=2
        Wait For Line On Uart    ID 0x555\tData = 0    timeout=1
        Wait For Line On Uart    ID 0x555\tData = 99    timeout=2
        Wait For Line On Uart    Driver stopped    timeout=2
    END
    Wait For Line On Uart    Driver uninstalled    timeout=2
    ${sent}=    Execute Command    sysbus.twai0 FramesSent
    Should Be Equal As Integers    ${sent}    300

Should Exchange Frames Between Master Slave And Listen Only Nodes
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/twai_network.resc
    ${m}=    Create Terminal Tester    sysbus.uart0    machine=master    defaultPauseEmulation=True
    ${s}=    Create Terminal Tester    sysbus.uart0    machine=slave    defaultPauseEmulation=True
    ${l}=    Create Terminal Tester    sysbus.uart0    machine=listen_only    defaultPauseEmulation=True
    Wait For Line On Uart    TWAI Master: Transmitting ping    timeout=3    testerId=${m}
    Wait For Line On Uart    TWAI Slave: Transmitted ping response    timeout=6    testerId=${s}
    Wait For Line On Uart    TWAI Master: Transmitted start command    timeout=3    testerId=${m}
    Wait For Line On Uart    TWAI Master: Received data value 49    timeout=10    testerId=${m}
    Wait For Line On Uart    TWAI Slave: Transmitted stop response    timeout=3    testerId=${s}
    Wait For Line On Uart    TWAI Master: Driver uninstalled    timeout=20    testerId=${m}
    Wait For Line On Uart    TWAI Slave: Driver uninstalled    timeout=20    testerId=${s}
    Wait For Line On Uart    TWAI Listen Only: Received master ping    timeout=1    testerId=${l}
    Wait For Line On Uart    TWAI Listen Only: Received data value 49    testerId=${l}
    Wait For Line On Uart    TWAI Listen Only: Driver uninstalled    timeout=20    testerId=${l}
