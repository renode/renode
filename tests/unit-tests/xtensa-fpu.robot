*** Variables ***
${DOUBLE_EXCP_VEC_MSG}              PC reached double exception vector

*** Keywords ***
Prepare ${cpuType} Machine
    Log                             Preparing Xtensa machine with model ${cpuType}
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString 'cpu: CPU.Xtensa @ sysbus { cpuType: "${cpuType}" }'
    Execute Command                 machine LoadPlatformDescriptionFromString 'irom: Memory.MappedMemory @ sysbus 0x40000000 { size: 0x60000 }'
    Execute Command                 machine LoadPlatformDescriptionFromString 'sram0: Memory.MappedMemory @ sysbus 0x40370000 { size: 0x8000 }'
    Execute Command                 cpu PC 0x40370000
    Execute Command                 cpu AddHook 0x400003C0 "cpu.InfoLog('${DOUBLE_EXCP_VEC_MSG}')"
    Execute Command                 sysbus LogPeripheralAccess irom

Test Basic Single Precision FP Instructions
    ${PC}=                          Execute Command  cpu PC
    # A basic test of single precision floating point instructions (add.s, sub.s, mul.s) on Xtensa cores with FPU support
    # Division is not tested - there is no single-instruction (float) division in Xtensa.
    # - Enable the FPU by writing 1 to CPENABLE
    # - Load bit patterns for three single precision values into integer registers
    # - Move the values to the floating-point registers f0, f1, and f2
    # - Perform addition, subtraction, and multiplication
    # - Move the results back to integer registers
    ${bytes}=                       Catenate
    # movi  a0, 1
    ...                             0x02, 0xa0, 0x01,
    # wsr.cpenable  a0
    ...                             0x00, 0xe0, 0x13,
    # rsync
    ...                             0x10, 0x20, 0x00,
    # Can't load the whole value in one instruction, load the high bits...
    # movi  a3, 0x406
    ...                             0x32, 0xa4, 0x06,
    # movi  a4, 0x3fa
    ...                             0x42, 0xa3, 0xfa,
    # movi  a5, 0xc0
    ...                             0x52, 0xa0, 0xc0,
    # ... and shift into place
    # slli  a3, a3, 20 ; a3 <- +3.50f (0x40600000)
    ...                             0xc0, 0x33, 0x01,
    # slli  a4, a4, 20 ; a4 <- +1.25f (0x3fa00000)
    ...                             0xc0, 0x44, 0x01,
    # slli  a5, a5, 24 ; a5 <- -2.00f (0xc0000000)
    ...                             0x80, 0x55, 0x01,
    # wfr  f0, a3
    ...                             0x50, 0x03, 0xfa,
    # wfr  f1, a4
    ...                             0x50, 0x14, 0xfa,
    # wfr  f2, a5
    ...                             0x50, 0x25, 0xfa,
    # add.s  f3, f0, f1 ; f3 <- 3.5 + 1.25
    ...                             0x10, 0x30, 0x0a,
    # sub.s  f4, f0, f1 ; f4 <- 3.5 - 1.25
    ...                             0x10, 0x40, 0x1a,
    # mul.s  f5, f0, f1 ; f5 <- 3.5 * 1.25
    ...                             0x10, 0x50, 0x2a,
    # mul.s  f6, f2, f3 ; f6 <- -2.0 * (3.5 + 1.25)
    ...                             0x30, 0x62, 0x2a,
    # rfr  a10, f3
    ...                             0x40, 0xa3, 0xfa,
    # rfr  a11, f4
    ...                             0x40, 0xb4, 0xfa,
    # rfr  a12, f5
    ...                             0x40, 0xc5, 0xfa,
    # rfr  a13, f6
    ...                             0x40, 0xd6, 0xfa,
    # loop: j loop
    ...                             0x06, 0xff, 0xff,
    Execute Command                 sysbus WriteBytes address=${PC} bytes=[${bytes}]
    Execute Command                 cpu Step 20
    # Read back the results from the integer registers and check that they match the expected values
    ${a10}=                         Execute Command  cpu GetRegister "A10"
    ${a11}=                         Execute Command  cpu GetRegister "A11"
    ${a12}=                         Execute Command  cpu GetRegister "A12"
    ${a13}=                         Execute Command  cpu GetRegister "A13"
    # 4.75f
    Should Be Equal as Numbers      ${a10}  0x40980000
    # 2.25f
    Should Be Equal as Numbers      ${a11}  0x40100000
    # 4.375f
    Should Be Equal as Numbers      ${a12}  0x408C0000
    # -9.5f
    Should Be Equal as Numbers      ${a13}  0xC1180000

*** Test Cases ***
Esp32 Should Handle Single Precision FP instructions
    Create Log Tester               1
    Register Failing Log String     ${DOUBLE_EXCP_VEC_MSG}
    Prepare esp32 Machine
    Test Basic Single Precision FP Instructions

Esp32s2 Should Fault on FP instruction
    [Tags]                          skipped

    Create Log Tester               1
    Prepare esp32s2 Machine
    Wait For Log Entry              opcode translator not found for esp32s2's opcode 'wfr'  timeout=0
    Wait For Log Entry              opcode translator not found for esp32s2's opcode 'rfr'  timeout=0
    Wait For Log Entry              opcode translator not found for esp32s2's opcode 'add.s'  timeout=0
    Wait For Log Entry              opcode translator not found for esp32s2's opcode 'sub.s'  timeout=0
    Wait For Log Entry              opcode translator not found for esp32s2's opcode 'mul.s'  timeout=0
    Run Keyword And Expect Error    0.0 != 1083703296.0  Test Basic Single Precision FP Instructions
    Wait For Log Entry              cpu: unimplemented opcode 'wfr' in slot 0 (pc = 4037001b)  timeout=0
    Wait For Log Entry              ${DOUBLE_EXCP_VEC_MSG}  timeout=0

Esp32s3 Should Handle Single Precision FP instructions
    Create Log Tester               1
    Register Failing Log String     ${DOUBLE_EXCP_VEC_MSG}
    Prepare esp32s3 Machine
    Test Basic Single Precision FP Instructions
