*** Variables ***
${URI}                                  @https://dl.antmicro.com/projects/renode
${BIN}                                  ${URI}/shell-demo-miv.elf-s_803248-ea4ddb074325b2cc1aae56800d099c7cf56e592a

${PLATFORM_MIV_EXECUTABLE_ARRAY_MEM}    SEPARATOR=\n
...                                     """
...                                     using "platforms/cpus/miv.repl"
...                                     // Unregister mapped memory
...                                     ddr: @none
...                                     // Register array memory and alias as ddr
...                                     ddr_array: Memory.ArrayMemory @ sysbus 0x80000000 as "ddr"
...                                     ${SPACE*4}size: 0x4000000
...                                     """

${PLATFORM_MIV_MIXED_OVERLAPPING}    SEPARATOR=\n
...                                     """
...                                     using "platforms/cpus/miv.repl"
...                                     ddr_overlay: Memory.ArrayMemory @ sysbus new Bus.BusPointRegistration { address: 0x80000000; cpu: cpu }
...                                     ${SPACE*4}size: 0x100
...                                     """

*** Keywords ***
Create Machine From Repl
    [Arguments]            ${repl_string}
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString ${repl_string}
    Create Terminal Tester          sysbus.uart  timeout=1  defaultPauseEmulation=True

Zephyr Console Should Work
    Wait For Prompt On Uart         uart:~$
    Write Line To Uart              help

    Wait For Line On Uart           Please press the <Tab> button to see all available commands.
    Wait For Line On Uart           ou can also use the <Tab> button to prompt or auto-complete all commands or its subcommands.
    Wait For Line On Uart           You can try to call commands with <-h> or <--help> parameter for more information.

Ensure Mapped Memory Is Overlayed With Array Memory
    # Overlayed mapped memory area shouldn't be loaded with code
    ${res0}=  Execute Command       ddr ReadDoubleWord 0x0
    ${res1}=  Execute Command       sysbus ReadDoubleWord 0x80000000
    Should Be Equal                 ${res0}  ${res1}
    Should Contain                  ${res0}  0x00000000
    # Array memory overlay should be filled with code
    ${res2}=  Execute Command       ddr_overlay ReadDoubleWord 0x0
    ${res3}=  Execute Command       sysbus ReadDoubleWord 0x80000000 cpu
    Should Be Equal                 ${res2}  ${res3}
    Should Contain                  ${res2}  0x00000297

Write Hooks Program
    [Arguments]                     ${program_addr}  ${pc}=${program_addr}
    ${program}=                     Catenate  SEPARATOR=${\n}
    ...                             nop  # Hook will be attached to this instruction
    ...                             loop:
    ...                                nop
    ...                                j loop
    Execute Command                 cpu AssembleBlock ${program_addr} "${program}"
    Execute Command                 cpu AddHook ${pc} "self.InfoLog('Hook Encountered')"
    Execute Command                 cpu PC ${pc}

*** Test Cases ***
Should Run Zephyr From Array Memory
    Create Machine From Repl        ${PLATFORM_MIV_EXECUTABLE_ARRAY_MEM}
    Execute Command                 sysbus LoadELF ${BIN}
    Zephyr Console Should Work

Should Execute From Mixed Memory Page
    Create Machine From Repl        ${PLATFORM_MIV_MIXED_OVERLAPPING}
    # cpu context passed to LoadELF command is important because of the CPU-specific overlay
    Execute Command                 sysbus LoadELF ${BIN} false cpu
    # ensure overlayed mapped memory was not loaded with code and therefore that program executes from the array memory overlay
    Ensure Mapped Memory Is Overlayed With Array Memory
    Zephyr Console Should Work

Should Not Repeat Hooks From Array Memory
    Create Machine From Repl        ${PLATFORM_MIV_EXECUTABLE_ARRAY_MEM}
    Write Hooks Program             0x80000000

    Create Log Tester               1  defaultPauseEmulation=true
    Wait For Log Entry              Hook Encountered
    Should Not Be In Log            Hook Encountered  # The hook should only be executed once

Should Not Repeat Hooks From Array Memory Using Virtual Addressing
    Create Machine From Repl        ${PLATFORM_MIV_EXECUTABLE_ARRAY_MEM}
    Write Hooks Program             0x81000000  0x80000000

    Execute Command                 cpu EnableExternalWindowMmu true
    ${window_index}=                Execute Command  cpu AcquireExternalMmuWindow 7  # 7 - rwx permissions
    Execute Command                 cpu SetMmuWindowStart ${window_index} 0x80000000
    Execute Command                 cpu SetMmuWindowEnd ${window_index} 0x80001000
    Execute Command                 cpu SetMmuWindowAddend ${window_index} 0x1000000
    Execute Command                 cpu SetMmuWindowPrivileges ${window_index} 7  # 7 - rwx permissions

    Create Log Tester               1  defaultPauseEmulation=true
    Wait For Log Entry              Hook Encountered
    Should Not Be In Log            Hook Encountered  # The hook should only be executed once

Local Mapped Memory Registration Should Override A Global Array Memory Registration
    ${platform}=                    Catenate  SEPARATOR=${\n}
    ...                             cpu: CPU.ARMv7R @ sysbus { cpuType:"cortex-r8" }
    ...                             mapped: Memory.MappedMemory @ {
    ...                             ${SPACE*8}sysbus new Bus.BusPointRegistration { address: 0x0; cpu: cpu };
    ...                             ${SPACE*8}sysbus 0x40000000
    ...                             }
    ...                             ${SPACE*4}size: 0x8000
    ...                             array: Memory.ArrayMemory @ sysbus 0x0
    ...                             ${SPACE*4}size: 0x8000

    # The code below was compiled on https://godbolt.org/
    # with ARM GCC 16.1.0 (unknown-eabi) and "-O3 -mcpu=cortex-r8" compiler flags.
    # =======================
    # #include <stdint.h>
    #
    # int main() {
    #     while(1) {
    #         for (volatile uint32_t memAddr=0x40000000ul; memAddr<0x40007000ul; memAddr+=4) {
    #             *(volatile uint32_t *)memAddr = memAddr;
    #         }
    #     }
    #     return 0;
    # }
    # =======================
    ${program}=                     Catenate  SEPARATOR=${\n}
    ...                             main:
    ...                                mov r2, #28672
    ...                                mov r0, #1073741824
    ...                                sub sp, sp, #8
    ...                                movt r2, 16384
    ...                             .L4:
    ...                                str r0, [sp, #4]
    ...                                ldr r3, [sp, #4]
    ...                                cmp r3, r2
    ...                                bcs .L4
    ...                             .L3:
    ...                                ldr r3, [sp, #4]
    ...                                ldr r1, [sp, #4]
    ...                                str r1, [r3]
    ...                                ldr r3, [sp, #4]
    ...                                add r3, r3, #4
    ...                                str r3, [sp, #4]
    ...                                ldr r3, [sp, #4]
    ...                                cmp r3, r2
    ...                                bcc .L3
    ...                                b .L4

    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString """${platform}"""
    Execute Command                 cpu AssembleBlock 0x40007000 """${program}""" "armv7r"
    Execute Command                 cpu PC 0x40007000
    Execute Command                 cpu SP 0x7FFF

    Execute Command                 sysbus LogPeripheralAccess mapped true
    Execute Command                 sysbus LogPeripheralAccess array true

    Create Log Tester               0
    Execute Command                 emulation RunFor "0.003"
    # No memory should be accessed through the IO path
    Should Not Be In Log            ReadUInt32 from
    Should Not Be In Log            WriteByte to
