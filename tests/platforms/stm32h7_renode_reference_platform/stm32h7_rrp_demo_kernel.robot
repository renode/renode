*** Settings ***
Test Template                       Prepare Machine And Execute Command
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+cycles\\s+: Kernel cycles.
...                                 \\s+reboot\\s+: Reboot.
...                                 \\s+sleep\\s+: ms
...                                 \\s+thread\\s+: Kernel threads.
...                                 \\s+uptime\\s+: Kernel uptime. Can be called with the -p or --pretty options
...                                 \\s+version\\s+: Kernel version.

*** Keywords ***
Uptime Is Within Tolerance
    [Arguments]
    ...                             ${line}
    ...                             ${expected_ms}
    ...                             ${tolerance_ms}
    ${parts}=                       Split String  ${line}  ,
    ${seconds_part}=                Strip String  ${parts}[3]
    ${seconds_tokens}=              Split String  ${seconds_part}
    ${seconds}=                     Convert To Integer  ${seconds_tokens}[0]

    ${milliseconds_part}=           Strip String  ${parts}[4]
    ${milliseconds_tokens}=         Split String  ${milliseconds_part}
    ${milliseconds_text}=           Remove String  ${milliseconds_tokens}[0]  +
    ${milliseconds}=                Convert To Integer  ${milliseconds_text}

    ${total_ms}=                    Set Variable  ${{ ${seconds} * 1000 + ${milliseconds} }}
    Should Be True                  ${expected_ms} - ${tolerance_ms} <= $total_ms <= ${expected_ms} + ${tolerance_ms}

*** Test Cases ***
Should List KERNEL Commands
                                    kernel  ${COMMANDS}  treatAsRegex=true

Should Execute KERNEL CYCLES
                                    kernel cycles  cycles: \\d+ hw cycles  treatAsRegex=true

Should Execute KERNEL SLEEP
    [Template]                      NONE
    Prepare Machine
    # Zephyr counts in milliseconds, Renode in seconds
    Should Not Respond With         kernel sleep 1000
    ...                             demo:~$  timeout=1

Should Execute KERNEL THREAD
    [Template]                      NONE
    Prepare Machine
    Write Line To Uart              kernel thread list
    ${line}=                        Wait For Line On Uart  0x.* pot_read_worker  treatAsRegex=true
    ${addr}=                        Split String  ${line}[Line]
    Write Line To Uart              kernel thread kill ${addr}[0]
    Should Not Respond With         kernel thread list
    ...                             ${addr}[0] pot_read_worker

Should Execute KERNEL VERSION
                                    kernel version  Zephyr version .*  treatAsRegex=true

Should Execute KERNEL REBOOT
                                    kernel reboot  ${BOOT_BANNER}

Should Execute KERNEL UPTIME
    [Template]                      NONE
    Execute Command                 include @scripts/single-node/stm32h7_renode_reference_platform.resc
    Create Terminal Tester          ${UART}  defaultPauseEmulation=true

    Execute Command                 emulation RunFor "5"
    Wait For Line On Uart           ${BOOT_BANNER}  timeout=0

    Write Line To Uart              kernel uptime -p
    ${line}=                        Wait For Line On Uart  uptime.*  treatAsRegex=true
    Uptime Is Within Tolerance      ${line}[Line]  5000  250

    Execute Command                 emulation RunFor "5"
    Write Line To Uart              kernel uptime -p
    ${line}=                        Wait For Line On Uart  uptime.*  treatAsRegex=true
    Uptime Is Within Tolerance      ${line}[Line]  10000  250
