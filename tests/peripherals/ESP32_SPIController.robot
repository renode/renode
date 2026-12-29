*** Variables ***
${FLASH_SIZE}                       0x400000

# Registers of SPI1 of the ESP32 (ESP-IDF components/soc/esp32/register/soc/spi_reg.h)
${CMD}                              0x00
${ADDR}                             0x04
${CTRL}                             0x08
${RD_STATUS}                        0x10
${USER}                             0x1C
${USER1}                            0x20
${USER2}                            0x24
${MOSI_DLEN}                        0x28
${MISO_DLEN}                        0x2C
${W0}                               0x80

# Fields of CMD
${FLASH_WREN}                       0x40000000
${FLASH_WRDI}                       0x20000000
${FLASH_RDSR}                       0x08000000
${FLASH_WRSR}                       0x04000000
${FLASH_PP}                         0x02000000
${FLASH_SE}                         0x01000000
${FLASH_BE}                         0x00800000
${FLASH_CE}                         0x00400000
${USR}                              0x00040000
# Fields of CTRL
${FASTRD_MODE}                      0x2000
${WRSR_2B}                          0x400000
${FREAD_DIO}                        0x800000
# Fields of USER
${USR_COMMAND}                      0x80000000
${USR_ADDR}                         0x40000000
${USR_DUMMY}                        0x20000000
${USR_MISO}                         0x10000000
${USR_MOSI}                         0x08000000

# WEL of status register 1 and QE of status register 2 of the XM25QH32
${WEL}                              0x02
${QE}                               0x02

*** Keywords ***
Create Machine
    Execute Command                 mach create
    # The flash array sits on the system bus only for the tests to look into it
    Execute Command                 machine LoadPlatformDescriptionFromString "spi1: SPI.ESP32_SPIController @ sysbus 0x3FF42000 { generation: ESP32Generation.ESP32 }; flashMemory: Memory.MappedMemory @ sysbus 0x10000000 { size: ${FLASH_SIZE} }; flash: SPI.XMC_XM25QH @ spi1 { underlyingMemory: flashMemory }"

Write Register
    [Arguments]                     ${offset}  ${value}
    Execute Command                 spi1 WriteDoubleWord ${offset} ${value}

Read Register
    [Arguments]                     ${offset}
    ${value}=  Execute Command      spi1 ReadDoubleWord ${offset}
    ${value}=  Convert To Integer   ${value}
    RETURN                          ${value}

Flash Word Should Be Equal
    [Arguments]                     ${offset}  ${expected}
    ${value}=  Execute Command      flashMemory ReadDoubleWord ${offset}
    Should Be Equal As Integers     ${value}  ${expected}

Fill Flash Word
    [Arguments]                     ${offset}  ${value}
    Execute Command                 flashMemory WriteDoubleWord ${offset} ${value}

User Transfer
    [Arguments]                     ${command}  ${address}=${None}  ${address_bits}=24  ${miso_bits}=0
    ...                             ${mosi}=${None}  ${mosi_bytes}=4  ${dummy_cycles}=0  ${dio}=False
    # As ESP-IDF's spi_flash HAL sets up a transaction on the ESP32: the address left-aligned in ADDR and padded with
    # ones, the dummy phase in cycles, on two lines with FREAD_DIO, MOSI data in W0 (little-endian)
    ${phases}=  Set Variable        ${USR_COMMAND}
    ${lengths}=  Set Variable       0
    IF  $address is not None
        ${phases}=  Evaluate        ${phases} | ${USR_ADDR}
        ${lengths}=  Evaluate       ${lengths} | ((${address_bits} - 1) << 26)
        ${shift}=  Evaluate         32 - (${address_bits} & ~7)
        Write Register              ${ADDR}  ${{ (${address} << ${shift}) | ((1 << ${shift}) - 1) }}
    END
    IF  ${dummy_cycles} > 0
        ${phases}=  Evaluate        ${phases} | ${USR_DUMMY}
        ${lengths}=  Evaluate       ${lengths} | (${dummy_cycles} - 1)
    END
    Write Register                  ${USER1}  ${lengths}
    Write Register                  ${CTRL}  ${{ ${FASTRD_MODE} | (${FREAD_DIO} if ${dio} else 0) }}
    IF  ${miso_bits} > 0
        ${phases}=  Evaluate        ${phases} | ${USR_MISO}
        Write Register              ${MISO_DLEN}  ${{ ${miso_bits} - 1 }}
    END
    IF  $mosi is not None
        ${phases}=  Evaluate        ${phases} | ${USR_MOSI}
        Write Register              ${MOSI_DLEN}  ${{ 8 * ${mosi_bytes} - 1 }}
        Write Register              ${W0}  ${mosi}
    END
    Write Register                  ${USER}  ${phases}
    Write Register                  ${USER2}  ${{ (7 << 28) | ${command} }}
    Run Command Bit                 ${USR}
    ${data}=  Read Register         ${W0}
    RETURN                          ${data}

Write With User Transfer
    [Arguments]                     ${command}  ${address}=${None}  ${mosi}=${None}  ${mosi_bytes}=4
    # WREN, then a program, erase or write status command
    User Transfer                   0x06
    User Transfer                   ${command}  address=${address}  mosi=${mosi}  mosi_bytes=${mosi_bytes}

Run Command Bit
    [Arguments]                     ${bit}
    # A command of CMD is done at once: CMD reads back 0
    Write Register                  ${CMD}  ${bit}
    ${value}=  Read Register        ${CMD}
    Should Be Equal As Integers     ${value}  0

Program With Command Bit
    [Arguments]                     ${address}  ${data}  ${length}=4
    # As the ROM's SPIWrite: the address and the number of bytes in ADDR, the data in W0..
    Write Register                  ${W0}  ${data}
    Write Register                  ${ADDR}  ${{ ${address} | (${length} << 24) }}
    Run Command Bit                 ${FLASH_PP}

Erase With Command Bit
    [Arguments]                     ${bit}  ${address}=0
    Write Register                  ${ADDR}  ${address}
    Run Command Bit                 ${bit}

Read Status Register 1
    Run Command Bit                 ${FLASH_RDSR}
    ${status}=  Read Register       ${RD_STATUS}
    RETURN                          ${{ ${status} & 0xFF }}

Read Status Register 2
    # With a dummy cycle for the input delay, as ESP-IDF's bootloader_flash_unlock() reads it
    ${status}=  User Transfer       0x35  miso_bits=8  dummy_cycles=1
    RETURN                          ${{ ${status} & 0xFF }}

Write Enable Latch Should Be
    [Arguments]                     ${set}
    ${status}=  Read Status Register 1
    Should Be Equal As Strings      ${{ bool(${status} & ${WEL}) }}  ${set}

Record Flash Changes
    ${script}=  Catenate            SEPARATOR=\n
    ...                             flash_changes = []
    ...                             def record_flash_change(offset, length):
    ...                             ${SPACE*4}flash_changes.append("0x%X:0x%X" % (offset, length))
    ...                             self.Machine["sysbus.spi1.flash"].MemoryChanged += record_flash_change
    Execute Command                 python """${script}"""

Flash Changes Should Be
    [Arguments]                     @{expected}
    ${changes}=  Execute Command    python "import sys; sys.stdout.write(' '.join(flash_changes)); del flash_changes[:]"
    ${expected}=  Catenate          @{expected}
    Should Be Equal                 ${changes.strip()}  ${expected}

*** Test Cases ***
Should Read JEDEC ID With One Dummy Cycle
    Create Machine
    # ESP-IDF's application adds a dummy cycle to every command that reads data, for the input delay of the GPIO
    # matrix: one bit, not a byte of the flash
    ${id}=  User Transfer           0x9F  miso_bits=24  dummy_cycles=1
    # XMC, memory type 0x40, 4 MB
    Should Be Equal As Integers     ${{ ${id} & 0xFFFFFF }}  0x164020

Should Read DIO With Mode Bits And Dummy Cycles As One Byte
    Create Machine
    Fill Flash Word                 0x20000  0xA5A55A5A
    # As esp_flash_read() sets up a DIO read: 24 address bits and 4 mode bits, 3 dummy cycles on two lines
    ${data}=  User Transfer         0xBB  address=0x20000  address_bits=28  miso_bits=32  dummy_cycles=3  dio=True
    Should Be Equal As Integers     ${data}  0xA5A55A5A

Should Program And Erase With Command Bits
    Create Machine
    FOR  ${offset}  IN  0x50000  0x51000  0x60000
        Fill Flash Word             ${offset}  0x11111111
    END
    # As the ROM's esp_rom_spiflash functions do: WREN, PP, SE, BE, CE, RDSR polled for WEL
    Run Command Bit                 ${FLASH_WREN}
    Write Enable Latch Should Be    True
    Run Command Bit                 ${FLASH_WRDI}
    Write Enable Latch Should Be    False

    Run Command Bit                 ${FLASH_WREN}
    Program With Command Bit        0x50000  0x00FF00FF
    Flash Word Should Be Equal      0x50000  0x00110011
    Write Enable Latch Should Be    False

    # 4 KB sector
    Run Command Bit                 ${FLASH_WREN}
    Erase With Command Bit          ${FLASH_SE}  0x50000
    Flash Word Should Be Equal      0x50000  0xFFFFFFFF
    Flash Word Should Be Equal      0x51000  0x11111111
    # 64 KB block
    Run Command Bit                 ${FLASH_WREN}
    Erase With Command Bit          ${FLASH_BE}  0x50000
    Flash Word Should Be Equal      0x51000  0xFFFFFFFF
    Flash Word Should Be Equal      0x60000  0x11111111

    Run Command Bit                 ${FLASH_WREN}
    Erase With Command Bit          ${FLASH_CE}
    Flash Word Should Be Equal      0x60000  0xFFFFFFFF
    Write Enable Latch Should Be    False

Should Ignore Program And Erase Without Write Enable
    Create Machine
    FOR  ${offset}  IN  0x21000  0x50000  0x60000
        Fill Flash Word             ${offset}  0x11111111
    END
    User Transfer                   0x02  address=0x21000  mosi=0x00FF00FF
    User Transfer                   0x20  address=0x21000
    User Transfer                   0xC7
    Flash Word Should Be Equal      0x21000  0x11111111

    Program With Command Bit        0x50000  0x00FF00FF
    Erase With Command Bit          ${FLASH_SE}  0x50000
    Erase With Command Bit          ${FLASH_BE}  0x60000
    Erase With Command Bit          ${FLASH_CE}
    Flash Word Should Be Equal      0x50000  0x11111111
    Flash Word Should Be Equal      0x60000  0x11111111

    Write With User Transfer        0x02  0x21000  0x00FF00FF
    Flash Word Should Be Equal      0x21000  0x00110011
    Write With User Transfer        0x20  0x21000
    Flash Word Should Be Equal      0x21000  0xFFFFFFFF

Should Program By Clearing Bits Only
    Create Machine
    Write With User Transfer        0x20  0x22000
    Write With User Transfer        0x02  0x22000  0xFFFF0F0F
    Write With User Transfer        0x02  0x22000  0x0FF0FF00
    Flash Word Should Be Equal      0x22000  0x0FF00F00

Should Read Status Register 2 With 0x35 And Write It As Second Byte Of 0x01
    Create Machine
    # As ESP-IDF's bootloader clears the protection bits of a chip it has no driver for, keeping QE
    Write With User Transfer        0x01  mosi=${{ ${QE} << 8 }}  mosi_bytes=2
    ${status}=  Read Status Register 2
    Should Be Equal As Integers     ${status}  ${QE}
    User Transfer                   0x01  mosi=0  mosi_bytes=2
    ${status}=  Read Status Register 2
    Should Be Equal As Integers     ${status}  ${QE}

    # WRSR of CMD with WRSR_2B writes the two bytes from RD_STATUS
    Write Register                  ${CTRL}  ${WRSR_2B}
    Run Command Bit                 ${FLASH_WREN}
    Write Register                  ${RD_STATUS}  0
    Run Command Bit                 ${FLASH_WRSR}
    ${status}=  Read Status Register 2
    Should Be Equal As Integers     ${status}  0
    Write Register                  ${CTRL}  ${WRSR_2B}
    Run Command Bit                 ${FLASH_WREN}
    Write Register                  ${RD_STATUS}  ${{ ${QE} << 8 }}
    Run Command Bit                 ${FLASH_WRSR}
    ${status}=  Read Status Register 2
    Should Be Equal As Integers     ${status}  ${QE}

    # Without WRSR_2B only status register 1
    Write Register                  ${CTRL}  0
    Run Command Bit                 ${FLASH_WREN}
    Write Register                  ${RD_STATUS}  0
    Run Command Bit                 ${FLASH_WRSR}
    ${status}=  Read Status Register 2
    Should Be Equal As Integers     ${status}  ${QE}

Flash Should Report The Ranges Programs And Erases Change
    Create Machine
    Record Flash Changes
    Write With User Transfer        0x02  0x7FFFC  0x12345678
    Run Command Bit                 ${FLASH_WREN}
    Program With Command Bit        0x70000  0x00FF00FF
    Run Command Bit                 ${FLASH_WREN}
    Erase With Command Bit          ${FLASH_SE}  0x7F123
    Run Command Bit                 ${FLASH_WREN}
    Erase With Command Bit          ${FLASH_BE}  0x7F123
    Run Command Bit                 ${FLASH_WREN}
    Erase With Command Bit          ${FLASH_CE}
    Flash Changes Should Be         0x7FFFC:0x4  0x70000:0x4  0x7F000:0x1000  0x70000:0x10000  0x0:0x400000

    # Nothing without write enable
    User Transfer                   0x02  address=0x70000  mosi=0
    Program With Command Bit        0x70000  0
    Erase With Command Bit          ${FLASH_SE}  0x70000
    Flash Changes Should Be

Flash Should Keep Its Contents And Status Register 2 Over Reset
    Create Machine
    Write With User Transfer        0x20  0x23000
    Write With User Transfer        0x02  0x23000  0xC0FFEE00
    Write With User Transfer        0x01  mosi=${{ ${QE} << 8 }}  mosi_bytes=2
    Run Command Bit                 ${FLASH_WREN}

    Execute Command                 machine Reset
    # The controller and the volatile bits of the flash are reset
    ${data}=  Read Register         ${W0}
    Should Be Equal As Integers     ${data}  0
    Write Enable Latch Should Be    False

    Flash Word Should Be Equal      0x23000  0xC0FFEE00
    ${status}=  Read Status Register 2
    Should Be Equal As Integers     ${status}  ${QE}
