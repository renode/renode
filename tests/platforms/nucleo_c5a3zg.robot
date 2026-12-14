*** Variables ***
${UART}                             sysbus.lpuart1

${PROJECT_URL}                      https://dl.antmicro.com/projects/renode
${SHELL_SAMPLE}                     ${PROJECT_URL}/nucleo_c5a3zg--zephyr-shell_module.elf-s_1769124-51147b5390754b2c40e5c9c7a75ad96753985ee4

${PLATFORM}                         platforms/boards/nucleo_c5a3zg.repl

*** Keywords ***
Create Machine
    [Arguments]                     ${elf}

    Execute Command                 mach create
    Execute Command                 include @${PLATFORM}

    Execute Command                 sysbus LoadELF @${elf}

*** Test Cases ***
Should Run Zephyr Shell Sample
    Create Machine                  ${SHELL_SAMPLE}
    Create Terminal Tester          ${UART}

    Wait For Prompt On Uart         uart:~$
    Write Line To Uart
    Wait For Prompt On Uart         uart:~$
    Write Line To Uart              demo board
    Wait For Line On Uart           nucleo_c5a3zg
