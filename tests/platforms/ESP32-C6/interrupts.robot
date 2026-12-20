*** Settings ***
Documentation     Interrupt priorities (PLIC_MX threshold) and nesting, tests/fw/irq_check: a level 3 interrupt preempts a
...               level 1 handler; a level 1 interrupt waits for the end of a level 3 handler.
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Test Cases ***
Should Nest Interrupts By Priority
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/irq_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    IRQ preempt high_inside_low=1    timeout=2
    Wait For Line On Uart    IRQ mask low_inside_high=0    timeout=1
    Wait For Line On Uart    IRQ counts low=2 high=2    timeout=1
