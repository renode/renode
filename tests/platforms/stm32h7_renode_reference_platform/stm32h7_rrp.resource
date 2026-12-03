*** Variables ***
${RESC}                             stm32h7_renode_reference_platform.resc
${UART}                             sysbus.usart2
${BOOT_BANNER}                      Booting STM32H7 Renode Reference Platform Demo

*** Keywords ***
Prepare Machine
    Execute Command                 include @scripts/single-node/${RESC}
    Create Terminal Tester          ${UART}  defaultPauseEmulation=true
    Wait For Line On Uart           ${BOOT_BANNER}

Prepare Machine And Execute Command
    [Arguments]                     ${command}
    ...                             ${response}
    ...                             ${treatAsRegex}=False
    Prepare Machine
    Should Respond With             ${command}
    ...                             ${response}
    ...                             ${treatAsRegex}

Prepare Two Machines
    Execute Command                 include @scripts/multi-node/${RESC}
    ${testerId1}=                   Create Terminal Tester  ${UART}  machine=node1  defaultPauseEmulation=true
    ${testerId2}=                   Create Terminal Tester  ${UART}  machine=node2  defaultPauseEmulation=true
    Wait For Boot Banners           ${testerId1}  ${testerId2}
    RETURN                          ${testerId1}  ${testerId2}

Should Respond With
    [Arguments]                     ${command}
    ...                             ${response}
    ...                             ${treatAsRegex}=False
    Write Line To Uart              ${command}
    ${is_list}=                     Evaluate  isinstance($response, list)
    IF  $is_list
        Wait For Lines On Uart          ${response}  treatAsRegex=${treatAsRegex}
    ELSE
        Wait For Line On Uart           ${response}  treatAsRegex=${treatAsRegex}
    END

${testerId} Should Respond With
    [Arguments]                     ${command}
    ...                             ${response}
    ...                             ${treatAsRegex}=False
    Write Line To Uart              ${command}  testerId=${testerId}
    ${is_list}=                     Evaluate  isinstance($response, list)
    IF  $is_list
        Wait For Lines On Uart          ${response}  testerId=${testerId}  treatAsRegex=${treatAsRegex}
    ELSE
        Wait For Line On Uart           ${response}  testerId=${testerId}  treatAsRegex=${treatAsRegex}
    END

Should Not Respond With
    [Arguments]                     ${command}
    ...                             ${response}
    ...                             ${treatAsRegex}=False
    ...                             ${timeout}=1
    Write Line To Uart              ${command}
    Should Not Be On Uart           ${response}  treatAsRegex=${treatAsRegex}  timeout=${timeout}

Wait For Boot Banners
    [Arguments]                     ${testerId1}
    ...                             ${testerId2}
    Wait For Line On Uart           ${BOOT_BANNER}  testerId=${testerId1}
    Wait For Line On Uart           ${BOOT_BANNER}  testerId=${testerId2}
