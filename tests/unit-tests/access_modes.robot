*** Variables ***
${MEMORY_ADDRESS}                   0x4000
${CODE_ADDRESS}                     0x0
${STACK_POINTER}                    0x1000
${VECTOR_TABLE}                     SEPARATOR=${\n}
...                                 vector_table:
...                                   .word ${STACK_POINTER}   # SP
...                                   .word main + 1           # Reset
...                                   .word 0                  # NMI
...                                   .word 0                  # HardFault
...                                   .word 0                  # MemManage
...                                   .word bus_fault + 1      # BusFault
${BUSFAULT_HANDLER}                 0x18  # BusFault is at 0x14 in the vector table, the code immediatelly follows it

*** Keywords ***
Create Machine
    [Arguments]                     ${access_modes}
    ${platform}=                    Catenate  SEPARATOR=${\n}
    ...                             cpu: CPU.CortexM @ sysbus
    ...                             ${SPACE*4}cpuType: "cortex-m33"
    ...                             ${SPACE*4}nvic: nvic
    ...
    ...                             nvic: IRQControllers.NVIC @ sysbus 0xE000E000
    ...                             ${SPACE*4}-> cpu@0
    ...
    ...                             code: Memory.MappedMemory @ sysbus ${CODE_ADDRESS}
    ...                             ${SPACE*4}size: 0x1000
    ...                             ${SPACE*4}accessModes: .Read
    ...
    ...                             mem: Memory.MappedMemory @ sysbus ${MEMORY_ADDRESS}
    ...                             ${SPACE*4}size: 0x1000
    ...                             ${SPACE*4}accessModes: ${access_modes}

    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString """${platform}"""
    Execute Command                 nvic WriteDoubleWord 0xD24 0x20000  # Enable bus faults

Assemble Program
    [Arguments]                     @{lines}
    ${program}=                     Evaluate  "\\n".join($lines)
    Execute Command                 cpu AssembleBlock ${CODE_ADDRESS} """${program}"""
    Execute Command                 cpu VectorTableOffset ${CODE_ADDRESS}
    Execute Command                 logLevel -1 nvic

Step Program
    [Arguments]                     ${steps}
    Execute Command                 sysbus LogPeripheralAccess mem true
    Execute Command                 cpu Step ${steps}
    Execute Command                 sysbus LogPeripheralAccess mem false

*** Test Cases ***
Should Read And Write With All Priviledges
    Create Machine                  access_modes=.All
    Assemble Program
    ...                             ${VECTOR_TABLE}
    ...                             bus_fault: b .
    ...
    ...                             main:
    ...                               mov r3, #${MEMORY_ADDRESS}
    ...                               movs r0, #10
    ...                               str r0, [r3]
    ...                               ldr r3, [r3]

    Step Program                    4
    Register Should Be Equal        3  10
    Memory Should Be Equal          ${MEMORY_ADDRESS}  10

Should Not Read From Write Only Memory
    Create Machine                  access_modes=.Write
    Assemble Program
    ...                             ${VECTOR_TABLE}
    ...                             bus_fault: b .
    ...
    ...                             main:
    ...                               mov r3, #${MEMORY_ADDRESS}
    ...                               movs r0, #10
    ...                               str r0, [r3]
    ...                               ldr r3, [r3]

    Step Program                    4
    Memory Should Be Equal          ${MEMORY_ADDRESS}  10  # Store should succeed
    Register Should Be Equal        3  ${MEMORY_ADDRESS}   # Load should fail
    PC Should Be Equal              ${BUSFAULT_HANDLER}

Should Not Write To Read Only Memory
    Create Machine                  access_modes=.Read
    Store Double Word               ${MEMORY_ADDRESS}  20
    Assemble Program
    ...                             ${VECTOR_TABLE}
    ...                             bus_fault: b .
    ...
    ...                             main:
    ...                               mov r3, #${MEMORY_ADDRESS}
    ...                               movs r0, #10
    ...                               ldr r4, [r3]
    ...                               str r0, [r3]

    Step Program                    4
    Register Should Be Equal        4  20                  # Load should succeed
    Memory Should Be Equal          ${MEMORY_ADDRESS}  20  # Store should fail
    PC Should Be Equal              ${BUSFAULT_HANDLER}

Should Bus Fault Multiple Times
    Create Machine                  access_modes=.Write
    Store Double Word               ${MEMORY_ADDRESS}  20
    Execute Command                 cpu SetRegister 4 0xAABBCCDD

    Assemble Program
    ...                             ${VECTOR_TABLE}
    ...                             bus_fault: b main
    ...
    ...                             main:
    ...                              mov r3, #${MEMORY_ADDRESS}
    ...                              ldr r4, [r3]

    Step Program                    10
    Register Should Be Equal        4  0xAABBCCDD           # The load never succeded
    # Since the first BusFault is not cleared the second should be escalated to a HardFault and cause a lockup
    ${lockup}=                      Execute Command  cpu IsLockedUp
    Should Be True                  ${lockup}  The CPU did not lock up!

Should Map Memory Over A Peripheral
    ${platform}=                    Catenate  SEPARATOR=${\n}
    ...                             cpu: CPU.CortexM @ sysbus
    ...                             ${SPACE*4}cpuType: "cortex-m33"
    ...                             ${SPACE*4}nvic: nvic
    ...
    ...                             nvic: IRQControllers.NVIC @ sysbus 0xE000E000
    ...                             ${SPACE*4}-> cpu@0
    ...
    ...                             code: Memory.MappedMemory @ sysbus ${CODE_ADDRESS}
    ...                             ${SPACE*4}size: 0x1000
    ...                             ${SPACE*4}accessModes: .Read
    ...
    ...                             peri: Mocks.AccessModesTester @ sysbus ${MEMORY_ADDRESS}
    ...                             ${SPACE*4}preinit:
    ...                             ${SPACE*4}${SPACE*4}include @${CURDIR}/AccessModesTester.cs

    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString """${platform}"""

    Create Log Tester               0
    Assemble Program
    ...                             ${VECTOR_TABLE}
    ...                             bus_fault: b .
    ...
    ...                             main:
    ...                               mov r3, #${MEMORY_ADDRESS}
    ...                               movs r0, #0xAA
    ...                               str r0, [r3]
    ...                               ldr r4, [r3]
    ...                               str r0, [r3]
    ...                               ldr r4, [r3]
    ...                               ldr r4, [r3]
    ...                               str r0, [r3]

    Execute Command                 cpu Step 2  # Setup addresses

    Execute Command                 cpu Step 1  # Store through IO
    Wait For Log Entry              Unmapped write!

    Execute Command                 cpu Step 1  # Load through IO (and map the address for writing)
    Register Should Be Equal        4  0x11223344

    Execute Command                 cpu Step 1  # Store through a pointer
    Should Not Be In Log            Unmapped write!

    Execute Command                 cpu Step 1  # Load through IO (and map the address for both access types)
    Register Should Be Equal        4  0x44332211

    Execute Command                 cpu Step 1  # Load through a pointer
    Should Not Be In Log            Unmapped read!
    Register Should Be Equal        4  0xAA

    Execute Command                 peri Reset  # Reset the peripheral to remove all mapped segments

    Execute Command                 cpu Step 1  # Store through IO
    Wait For Log Entry              Unmapped write!
