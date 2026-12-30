*** Variables ***
# Registers of the eFuse controller of the ESP32 (ESP-IDF components/soc/esp32/register/soc/efuse_reg.h)
${BLK0_RDATA0}                      0x000
${BLK0_WDATA0}                      0x01C
${BLK1_RDATA0}                      0x038
${BLK1_WDATA0}                      0x098
${CLK}                              0x0F8
${CONF}                             0x0FC
${STATUS}                           0x100
${CMD}                              0x104
${INT_RAW}                          0x108
${INT_ST}                           0x10C
${INT_ENA}                          0x110
${INT_CLR}                          0x114
${DAC_CONF}                         0x118
${DEC_STATUS}                       0x11C
${DATE}                             0x1FC

# Bits of CMD
${READ_CMD}                         0x1
${PGM_CMD}                          0x2
# Bits of INT_RAW, INT_ST, INT_ENA and INT_CLR
${READ_DONE}                        0x1
${PGM_DONE}                         0x2
# OP_CODE of CONF before a read and a program (ESP-IDF components/soc/esp32/include/soc/efuse_defs.h)
${READ_OP_CODE}                     0x5AA5
${WRITE_OP_CODE}                    0x5A5A

# BLK0 has 7 words, BLK1, BLK2 and BLK3 8 each: an image has 31 words
${BLK0_WORDS}                       7
${WORDS}                            31

*** Keywords ***
Create Machine
    [Arguments]                     ${generation}=ESP32
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString "efuse: Miscellaneous.ESP32_EFUSE @ sysbus 0x3FF5A000 { generation: ESP32Generation.${generation} }"

Write Register
    [Arguments]                     ${offset}  ${value}
    Execute Command                 efuse WriteDoubleWord ${offset} ${value}

Read Register
    [Arguments]                     ${offset}
    ${value}=  Execute Command      efuse ReadDoubleWord ${offset}
    ${value}=  Convert To Integer   ${value}
    RETURN                          ${value}

Register Should Be Equal
    [Arguments]                     ${offset}  ${expected}
    ${value}=  Execute Command      efuse ReadDoubleWord ${offset}
    Should Be Equal As Integers     ${value}  ${expected}

Image Word
    [Arguments]                     ${index}
    # A different value in every byte of the image: word i is (i + 1) * 0x01010101
    RETURN                          ${{ (${index} + 1) * 0x01010101 }}

Load Image File
    [Arguments]                     ${image}
    ${path}=  Allocate Temporary File
    Create Binary File              ${path}  ${image}
    Execute Command                 efuse LoadImage @${path}

Load Image
    # The image of BLK0..BLK3 as Espressif's QEMU keeps it: the words of the blocks in order, little-endian
    ${image}=  Evaluate             b"".join(((i + 1) * 0x01010101).to_bytes(4, "little") for i in range(${WORDS}))
    Load Image File                 ${image}

RDATA Offset
    [Arguments]                     ${index}
    # The RDATA register of word `index` of the image: BLK0_RDATA0..6, then BLK1_RDATA0..7, BLK2_RDATA0..7 and
    # BLK3_RDATA0..7 after the WDATA registers of BLK0
    RETURN                          ${{ 4 * ${index} if ${index} < ${BLK0_WORDS} else ${BLK1_RDATA0} + 4 * (${index} - ${BLK0_WORDS}) }}

WDATA Offset
    [Arguments]                     ${index}
    RETURN                          ${{ ${BLK0_WDATA0} + 4 * ${index} if ${index} < ${BLK0_WORDS} else ${BLK1_WDATA0} + 4 * (${index} - ${BLK0_WORDS}) }}

RDATA Should Be
    [Arguments]                     ${index}  ${expected}
    ${offset}=  RDATA Offset        ${index}
    Register Should Be Equal        ${offset}  ${expected}

RDATA Should Show The Image
    FOR  ${index}  IN RANGE  ${WORDS}
        ${word}=  Image Word        ${index}
        RDATA Should Be             ${index}  ${word}
    END

Write WDATA
    [Arguments]                     ${index}  ${value}
    ${offset}=  WDATA Offset        ${index}
    Write Register                  ${offset}  ${value}

Run Command
    [Arguments]                     ${op_code}  ${command}
    # As ESP-IDF's efuse_hal_read() and efuse_hal_program() begin: OP_CODE, then CMD, which they poll until it reads 0
    Write Register                  ${CONF}  ${op_code}
    Write Register                  ${CMD}  ${command}

*** Test Cases ***
Should Show The Image In The RDATA Registers Of BLK0 To BLK3
    Create Machine
    FOR  ${index}  IN RANGE  ${WORDS}
        RDATA Should Be             ${index}  0
    END
    Load Image
    RDATA Should Show The Image

    FOR  ${index}  IN RANGE  ${WORDS}
        ${offset}=  WDATA Offset    ${index}
        Register Should Be Equal    ${offset}  0
    END
    # The RDATA registers are read-only
    Write Register                  ${BLK0_RDATA0}  0
    Write Register                  ${BLK1_RDATA0}  0
    RDATA Should Show The Image

Should Reject An Image Of Another Size
    Create Machine
    Run Keyword And Expect Error    *123 bytes, expected 124*  Load Image File  ${{ bytes(123) }}
    Run Keyword And Expect Error    *125 bytes, expected 124*  Load Image File  ${{ bytes(125) }}
    RDATA Should Be                 0  0

Should Read The Command Back Once
    Create Machine
    # The ROM's reset handler resets the chip unless the first read of CMD after a read command still sees it
    Run Command                     ${READ_OP_CODE}  ${READ_CMD}
    Register Should Be Equal        ${CMD}  ${READ_CMD}
    Register Should Be Equal        ${CMD}  0
    Register Should Be Equal        ${CMD}  0

    Run Command                     ${WRITE_OP_CODE}  ${PGM_CMD}
    Register Should Be Equal        ${CMD}  ${PGM_CMD}
    Register Should Be Equal        ${CMD}  0

Should Raise And Clear The Done Interrupts
    Create Machine
    Run Command                     ${READ_OP_CODE}  ${READ_CMD}
    Register Should Be Equal        ${INT_RAW}  ${READ_DONE}
    # INT_ST shows only what INT_ENA enables
    Register Should Be Equal        ${INT_ST}  0
    Write Register                  ${INT_ENA}  ${READ_DONE}
    Register Should Be Equal        ${INT_ST}  ${READ_DONE}

    Run Command                     ${WRITE_OP_CODE}  ${PGM_CMD}
    Register Should Be Equal        ${INT_RAW}  ${{ ${READ_DONE} | ${PGM_DONE} }}
    Register Should Be Equal        ${INT_ST}  ${READ_DONE}
    Write Register                  ${INT_ENA}  ${{ ${READ_DONE} | ${PGM_DONE} }}
    Register Should Be Equal        ${INT_ST}  ${{ ${READ_DONE} | ${PGM_DONE} }}

    # INT_CLR clears the bits written with 1 and reads 0
    Write Register                  ${INT_CLR}  ${READ_DONE}
    Register Should Be Equal        ${INT_RAW}  ${PGM_DONE}
    Register Should Be Equal        ${INT_ST}  ${PGM_DONE}
    Register Should Be Equal        ${INT_CLR}  0
    Write Register                  ${INT_CLR}  ${PGM_DONE}
    Register Should Be Equal        ${INT_RAW}  0
    Register Should Be Equal        ${INT_ST}  0
    # INT_RAW and INT_ST are read-only
    Write Register                  ${INT_RAW}  ${{ ${READ_DONE} | ${PGM_DONE} }}
    Write Register                  ${INT_ST}  ${{ ${READ_DONE} | ${PGM_DONE} }}
    Register Should Be Equal        ${INT_RAW}  0
    Register Should Be Equal        ${INT_ST}  0

Should OR WDATA Into The Fuses And Show Them After A Read
    Create Machine
    Load Image
    # A word of BLK0 and the last word of BLK3; programming cannot clear the bits the image has set
    Write WDATA                     3  0x80000000
    Write WDATA                     30  0xF0F0F0F0
    Run Command                     ${WRITE_OP_CODE}  ${PGM_CMD}
    Register Should Be Equal        ${INT_RAW}  ${PGM_DONE}

    # RDATA shows the fuses as of the last read
    RDATA Should Show The Image
    Run Command                     ${READ_OP_CODE}  ${READ_CMD}
    RDATA Should Be                 3  0x84040404
    RDATA Should Be                 30  0xFFFFFFFF
    RDATA Should Be                 29  0x1E1E1E1E
    Register Should Be Equal        ${INT_RAW}  ${{ ${READ_DONE} | ${PGM_DONE} }}

    # A write of both commands programs, then reads
    Write WDATA                     3  0x00000001
    Write Register                  ${CMD}  ${{ ${PGM_CMD} | ${READ_CMD} }}
    Register Should Be Equal        ${CMD}  ${{ ${PGM_CMD} | ${READ_CMD} }}
    RDATA Should Be                 3  0x84040405

Should Keep The Fuses Over A Reset, Which Reads Them
    Create Machine
    Load Image
    Write WDATA                     0  0x80000000
    Write WDATA                     7  0x80000000
    Run Command                     ${WRITE_OP_CODE}  ${PGM_CMD}
    RDATA Should Be                 0  0x01010101
    RDATA Should Be                 7  0x08080808

    Execute Command                 machine Reset
    RDATA Should Be                 0  0x81010101
    RDATA Should Be                 7  0x88080808
    ${offset}=  WDATA Offset        0
    Register Should Be Equal        ${offset}  0
    ${offset}=  WDATA Offset        7
    Register Should Be Equal        ${offset}  0

Should Reset The Other Registers To Their Reset Values
    Create Machine
    Register Should Be Equal        ${CLK}  0x4052
    Register Should Be Equal        ${CONF}  0x10000
    Register Should Be Equal        ${STATUS}  0
    Register Should Be Equal        ${CMD}  0
    Register Should Be Equal        ${INT_RAW}  0
    Register Should Be Equal        ${INT_ST}  0
    Register Should Be Equal        ${INT_ENA}  0
    Register Should Be Equal        ${DAC_CONF}  0x28
    Register Should Be Equal        ${DEC_STATUS}  0
    Register Should Be Equal        ${DATE}  0x16042600

    # They keep the fields of efuse_reg.h; STATUS, DEC_STATUS and DATE are read-only
    FOR  ${register}  IN  ${CLK}  ${CONF}  ${STATUS}  ${INT_ENA}  ${DAC_CONF}  ${DEC_STATUS}  ${DATE}
        Write Register              ${register}  0xFFFFFFFF
    END
    Register Should Be Equal        ${CLK}  0x1FFFF
    Register Should Be Equal        ${CONF}  0x1FFFF
    Register Should Be Equal        ${STATUS}  0
    Register Should Be Equal        ${INT_ENA}  0x3
    Register Should Be Equal        ${DAC_CONF}  0x1FF
    Register Should Be Equal        ${DEC_STATUS}  0
    Register Should Be Equal        ${DATE}  0x16042600

    Execute Command                 machine Reset
    Register Should Be Equal        ${CLK}  0x4052
    Register Should Be Equal        ${CONF}  0x10000
    Register Should Be Equal        ${INT_ENA}  0
    Register Should Be Equal        ${DAC_CONF}  0x28

Should Not Support The ESP32-S2 And ESP32-S3
    # Their eFuse controllers have another register layout
    Run Keyword And Expect Error    *ESP32S2 is not supported by this model*  Create Machine  ESP32S2
    Run Keyword And Expect Error    *ESP32S3 is not supported by this model*  Create Machine  ESP32S3
