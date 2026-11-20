*** Variables ***
${PROMPT}                     uart:~$

*** Test Cases ***
Should Boot Zephyr Shell
    [Tags]                    zephyr  uart
    Execute Command           include @scripts/single-node/andes_ae350_d25f_zephyr.resc
    Create Terminal Tester    sysbus.uart1

    Wait For Prompt On Uart   ${PROMPT}
    Write Line To Uart        version
    Wait For Line On Uart     Zephyr version 4.5.99
