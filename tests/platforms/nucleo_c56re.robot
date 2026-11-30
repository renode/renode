*** Variables ***
${UART}                             sysbus.usart2

${PROJECT_URL}                      https://dl.antmicro.com/projects/renode
${SHELL_SAMPLE}                     ${PROJECT_URL}/nucleo_c562re--zephyr-shell_module.elf-s_1865564-c8c45478e7cee8613b92240d18bd1ff5f4706427

# STM32C5A3 is a superset of STM32C56x
${PLATFORM}                         platforms/cpus/stm32c5a3.repl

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
    Wait For Line On Uart           nucleo_c562re
