*** Variables ***
${UART}=                               sysbus.uart

*** Test Cases ***
Should Boot To Prompt
    Execute Command                    include @scripts/single-node/kendryte_k210.resc
    Create Terminal Tester             ${UART}  defaultPauseEmulation=true
    Wait For Prompt On Uart            / #
    Write Line To Uart                 ls
    Wait For Line On Uart              bin +dev +etc +proc +root +sbin +sys +tmp +usr  treatAsRegex=true
