*** Variables ***
${PROMPT}                     uart:~$

*** Test Cases ***
Should List Both Zephyr Idle Threads
    [Tags]                    zephyr  uart
    Execute Command           include @scripts/single-node/andes_ae350_a25_smp_zephyr.resc
    Create Terminal Tester    sysbus.uart1

    Wait For Prompt On Uart   ${PROMPT}
    Write Line To Uart        kernel thread list
    # Each core has its own idle thread, see https://github.com/zephyrproject-rtos/zephyr/blob/e933642266335706aeccd0ca63a494689bb23391/kernel/init.c#L362-L364
    Wait For Line On Uart     idle 01
    Wait For Line On Uart     idle 00
