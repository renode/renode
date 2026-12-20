*** Settings ***
Documentation     Emulation state can be saved and loaded back (no Python hooks left in the machine).
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Variables ***
${STATE}          ${TEMPDIR}/hello_world.save

*** Test Cases ***
Should Save And Load State
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/hello_world.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    Restarting in 9 seconds...    timeout=3
    Execute Command    Save @${STATE}
    Execute Command    Clear
    Execute Command    Load @${STATE}
    Execute Command    mach set 0
    ${t}=    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    Restarting in 8 seconds...    timeout=1.5    testerId=${t}
    # the restart after a load must still go through the bootloader model
    Wait For Line On Uart    Restarting now.    timeout=10    testerId=${t}
    Wait For Line On Uart    Hello world!    timeout=2    testerId=${t}
