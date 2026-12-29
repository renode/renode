*** Variables ***
${PLATFORM}                         SEPARATOR=${\n}
...                                 """
...                                 dport: Miscellaneous.ESP32_DPORT @ {
...                                 ${SPACE*8}sysbus 0x3FF00000;
...                                 ${SPACE*8}sysbus new Bus.BusMultiRegistration { address: 0x3FF10000; size: 0x4000; region: "mmu" }
...                                 ${SPACE*4}}
...                                 ${SPACE*4}flash: flash
...                                 ${SPACE*4}dromWindow: dromWindow
...                                 ${SPACE*4}iromWindow: iromWindow
...                                 ${EMPTY}
...                                 dromWindow: Memory.MappedMemory @ sysbus 0x3F400000
...                                 ${SPACE*4}size: 0x400000
...                                 ${EMPTY}
...                                 iromWindow: Memory.MappedMemory @ sysbus 0x400D0000
...                                 ${SPACE*4}size: 0xB30000
...                                 ${EMPTY}
...                                 spi1: SPI.ESP32_SPIController @ sysbus 0x3FF42000
...                                 ${SPACE*4}generation: ESP32Generation.ESP32
...                                 ${EMPTY}
...                                 // The flash array sits on the system bus only for the tests to fill it
...                                 flashMemory: Memory.MappedMemory @ sysbus 0x10000000
...                                 ${SPACE*4}size: 0x400000
...                                 ${EMPTY}
...                                 flash: SPI.GenericSpiFlash @ spi1
...                                 ${SPACE*4}underlyingMemory: flashMemory
...                                 ${SPACE*4}manufacturerId: 0xC8
...                                 ${SPACE*4}memoryType: 0x40
...                                 ${EMPTY}
...                                 uart0: UART.ESP32_UART @ sysbus 0x3FF40000
...                                 ${EMPTY}
...                                 uart1: UART.ESP32_UART @ sysbus 0x3FF50000
...                                 """

# Registers of the DPORT block of the ESP32 (ESP-IDF components/soc/esp32/register/soc/dport_reg.h)
${PRO_CACHE_CTRL}                   0x040
${APP_CACHE_CTRL}                   0x058
${PERIP_CLK_EN}                     0x0C0
${PERIP_RST_EN}                     0x0C4
${CORE_RST_EN}                      0x0D0
${CPU_INTR_FROM_CPU_0}              0x0DC
${PRO_INTR_STATUS_0}                0x0EC
${APP_INTR_STATUS_0}                0x0F8
# The maps of source 0; the map of source n is 4 * n bytes further
${PRO_MAC_INTR_MAP}                 0x104
${APP_MAC_INTR_MAP}                 0x218
${PRO_GPIO_INTERRUPT_MAP}           0x15C
${PRO_GPIO_INTERRUPT_NMI_MAP}       0x160
${APP_GPIO_INTERRUPT_MAP}           0x270
${APP_GPIO_INTERRUPT_NMI_MAP}       0x274
${PRO_DCACHE_DBUG0}                 0x3F0
${APP_DCACHE_DBUG0}                 0x418
${IMMU_TABLE5}                      0x518
${DATE}                             0xFFC

# Fields of PRO_CACHE_CTRL and APP_CACHE_CTRL
${CACHE_ENABLE}                     0x08
${CACHE_FLUSH_ENA}                  0x10
${CACHE_FLUSH_DONE}                 0x20
# CACHE_STATE of DCACHE_DBUG0 reading 1: idle
${CACHE_STATE_IDLE}                 0x80
# Bits of PERIP_RST_EN and CORE_RST_EN
${UART_RST}                         0x04
${UART1_RST}                        0x20
${EMAC_RST}                         0x80

# The MMU tables of the PRO CPU and of the APP CPU, and the invalid bit of an entry
${PRO_MMU_TABLE}                    0x3FF10000
${APP_MMU_TABLE}                    0x3FF12000
${MMU_INVALID}                      0x100
# The cache windows: DROM0, which entries 0..63 map, and the instruction space from 0x400D0000, which entry 77 maps
${DROM}                             0x3F400000
${IROM}                             0x400D0000
${IROM_ENTRY}                       77

# Interrupt sources (ESP-IDF components/soc/esp32/include/soc/interrupts.h)
${GPIO_SOURCE}                      22
${GPIO_NMI_SOURCE}                  23
${FROM_CPU_SOURCE_0}                24
${UART0_SOURCE}                     34
${UART1_SOURCE}                     35
# Every map after a reset: 16, an internal interrupt of the core
${MAP_RESET_VALUE}                  16

# Registers and CMD bits of SPI1 of the ESP32 (ESP-IDF components/soc/esp32/register/soc/spi_reg.h)
${SPI_CMD}                          0x00
${SPI_ADDR}                         0x04
${SPI_W0}                           0x80
${FLASH_WREN}                       0x40000000
${FLASH_PP}                         0x02000000
${FLASH_SE}                         0x01000000

# INT_ENA of a UART of the ESP32
${UART_INT_ENA}                     0x0C

*** Keywords ***
Create Machine
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString ${PLATFORM}

Write Register
    [Arguments]                     ${offset}  ${value}
    Execute Command                 dport WriteDoubleWord ${offset} ${value}

Read Register
    [Arguments]                     ${offset}
    ${value}=  Execute Command      dport ReadDoubleWord ${offset}
    ${value}=  Convert To Integer   ${value}
    RETURN                          ${value}

Register Should Be Equal
    [Arguments]                     ${offset}  ${expected}
    ${value}=  Execute Command      dport ReadDoubleWord ${offset}
    Should Be Equal As Integers     ${value}  ${expected}

Bus Word Should Be Equal
    [Arguments]                     ${address}  ${expected}
    ${value}=  Execute Command      sysbus ReadDoubleWord ${address}
    Should Be Equal As Integers     ${value}  ${expected}

Fill Flash Word
    [Arguments]                     ${offset}  ${value}
    Execute Command                 flashMemory WriteDoubleWord ${offset} ${value}

Map Source
    [Arguments]                     ${first_map}  ${source}  ${interrupt}
    Write Register                  ${{ ${first_map} + 4 * ${source} }}  ${interrupt}

Set Source
    [Arguments]                     ${source}  ${level}
    Execute Command                 dport OnGPIO ${source} ${level}

CPU Interrupts Should Be
    [Arguments]                     @{expected}
    # Outputs 0..31 are the interrupts of the PRO CPU, 32..63 those of the APP CPU
    ${raised}=  Execute Command     python "import sys; dport = self.Machine['sysbus.dport']; sys.stdout.write(' '.join(('PRO%d' % i) if i < 32 else ('APP%d' % (i - 32)) for i in range(64) if dport.Connections[i].IsSet))"
    ${expected}=  Catenate          @{expected}
    Should Be Equal                 ${raised.strip()}  ${expected}

Source Levels Should Be
    [Arguments]                     ${status_0}  ${status_1}  ${status_2}
    FOR  ${first}  IN  ${PRO_INTR_STATUS_0}  ${APP_INTR_STATUS_0}
        Register Should Be Equal    ${first}  ${status_0}
        Register Should Be Equal    ${{ ${first} + 4 }}  ${status_1}
        Register Should Be Equal    ${{ ${first} + 8 }}  ${status_2}
    END

Write MMU Entry
    [Arguments]                     ${entry}  ${value}  ${table}=${PRO_MMU_TABLE}
    Execute Command                 sysbus WriteDoubleWord ${{ ${table} + 4 * ${entry} }} ${value}

MMU Entry Should Be Equal
    [Arguments]                     ${entry}  ${expected}  ${table}=${PRO_MMU_TABLE}
    Bus Word Should Be Equal        ${{ ${table} + 4 * ${entry} }}  ${expected}

Enable Cache
    Write Register                  ${PRO_CACHE_CTRL}  ${CACHE_ENABLE}

Flush Cache
    # As the ROM's Cache_Flush: FLUSH_ENA, then FLUSH_DONE
    Write Register                  ${PRO_CACHE_CTRL}  ${{ ${CACHE_ENABLE} | ${CACHE_FLUSH_ENA} }}
    ${control}=  Read Register      ${PRO_CACHE_CTRL}
    Should Be Equal As Integers     ${{ ${control} & (${CACHE_FLUSH_ENA} | ${CACHE_FLUSH_DONE}) }}  ${CACHE_FLUSH_DONE}

Run SPI1 Command
    [Arguments]                     ${bit}
    Execute Command                 spi1 WriteDoubleWord ${SPI_CMD} ${bit}

Program Flash Word
    [Arguments]                     ${address}  ${data}
    # As the ROM's SPIWrite through SPI1: WREN, then PP with the address and the number of bytes in ADDR, the data in W0
    Run SPI1 Command                ${FLASH_WREN}
    Execute Command                 spi1 WriteDoubleWord ${SPI_W0} ${data}
    Execute Command                 spi1 WriteDoubleWord ${SPI_ADDR} ${{ ${address} | (4 << 24) }}
    Run SPI1 Command                ${FLASH_PP}

Erase Flash Sector
    [Arguments]                     ${address}
    Run SPI1 Command                ${FLASH_WREN}
    Execute Command                 spi1 WriteDoubleWord ${SPI_ADDR} ${address}
    Run SPI1 Command                ${FLASH_SE}

UART Interrupt Enable Should Be Equal
    [Arguments]                     ${uart}  ${expected}
    ${value}=  Execute Command      ${uart} ReadDoubleWord ${UART_INT_ENA}
    Should Be Equal As Integers     ${value}  ${expected}

*** Test Cases ***
Should Route A Source To The Interrupts Of Both CPUs
    Create Machine
    # Every map is 16 after a reset, an internal interrupt of the core: a raised source reaches neither CPU
    Register Should Be Equal        ${{ ${PRO_MAC_INTR_MAP} + 4 * ${UART0_SOURCE} }}  ${MAP_RESET_VALUE}
    Register Should Be Equal        ${{ ${APP_MAC_INTR_MAP} + 4 * ${UART0_SOURCE} }}  ${MAP_RESET_VALUE}
    Set Source                      ${UART0_SOURCE}  true
    CPU Interrupts Should Be

    Map Source                      ${PRO_MAC_INTR_MAP}  ${UART0_SOURCE}  3
    CPU Interrupts Should Be        PRO3
    Map Source                      ${APP_MAC_INTR_MAP}  ${UART0_SOURCE}  5
    CPU Interrupts Should Be        PRO3  APP5
    # Moving a raised source moves its CPU interrupt
    Map Source                      ${PRO_MAC_INTR_MAP}  ${UART0_SOURCE}  4
    CPU Interrupts Should Be        PRO4  APP5
    Set Source                      ${UART0_SOURCE}  false
    CPU Interrupts Should Be
    Set Source                      ${UART0_SOURCE}  true
    CPU Interrupts Should Be        PRO4  APP5

Should Not Route A Source Mapped To An Internal Interrupt
    Create Machine
    Map Source                      ${PRO_MAC_INTR_MAP}  ${UART0_SOURCE}  31
    Map Source                      ${APP_MAC_INTR_MAP}  ${UART0_SOURCE}  0
    Set Source                      ${UART0_SOURCE}  true
    CPU Interrupts Should Be        PRO31  APP0
    # ESP-IDF disconnects a source by mapping it to 6 (ETS_INVALID_INUM); 7, 11, 15, 16 and 29 are internal as well
    FOR  ${interrupt}  IN  6  7  11  15  16  29
        Map Source                  ${PRO_MAC_INTR_MAP}  ${UART0_SOURCE}  ${interrupt}
        Map Source                  ${APP_MAC_INTR_MAP}  ${UART0_SOURCE}  ${interrupt}
        CPU Interrupts Should Be
    END

Should OR The Sources Routed To One Interrupt
    Create Machine
    Map Source                      ${PRO_MAC_INTR_MAP}  ${UART0_SOURCE}  9
    Map Source                      ${PRO_MAC_INTR_MAP}  ${UART1_SOURCE}  9
    Set Source                      ${UART0_SOURCE}  true
    Set Source                      ${UART1_SOURCE}  true
    Set Source                      ${UART0_SOURCE}  false
    CPU Interrupts Should Be        PRO9
    Set Source                      ${UART1_SOURCE}  false
    CPU Interrupts Should Be

Should Route The GPIO Sources Through The GPIO Maps Of Both CPUs
    Create Machine
    # Input 22 is the GPIO interrupt and 23 the GPIO NMI; the APP CPU's maps of these inputs are its GPIO maps
    Write Register                  ${PRO_GPIO_INTERRUPT_MAP}  10
    Write Register                  ${APP_GPIO_INTERRUPT_MAP}  12
    Write Register                  ${PRO_GPIO_INTERRUPT_NMI_MAP}  14
    Write Register                  ${APP_GPIO_INTERRUPT_NMI_MAP}  13
    Set Source                      ${GPIO_SOURCE}  true
    CPU Interrupts Should Be        PRO10  APP12
    Set Source                      ${GPIO_NMI_SOURCE}  true
    CPU Interrupts Should Be        PRO10  PRO14  APP12  APP13
    Set Source                      ${GPIO_SOURCE}  false
    CPU Interrupts Should Be        PRO14  APP13

CPU_INTR_FROM_CPU Should Raise Sources 24 To 27
    Create Machine
    FOR  ${n}  IN RANGE  4
        ${source}=  Evaluate        ${FROM_CPU_SOURCE_0} + ${n}
        Map Source                  ${PRO_MAC_INTR_MAP}  ${source}  2
        Map Source                  ${APP_MAC_INTR_MAP}  ${source}  3
        Write Register              ${{ ${CPU_INTR_FROM_CPU_0} + 4 * ${n} }}  1
        Register Should Be Equal    ${{ ${CPU_INTR_FROM_CPU_0} + 4 * ${n} }}  1
        Source Levels Should Be     ${{ 1 << ${source} }}  0  0
        CPU Interrupts Should Be    PRO2  APP3
        # The register holds bit 0 alone
        Write Register              ${{ ${CPU_INTR_FROM_CPU_0} + 4 * ${n} }}  0xFFFFFFFE
        Register Should Be Equal    ${{ ${CPU_INTR_FROM_CPU_0} + 4 * ${n} }}  0
        Source Levels Should Be     0  0  0
        CPU Interrupts Should Be
    END

INTR_STATUS Should Show The Levels Of The Sources
    Create Machine
    # Sources 5, 40 and 66, one in each status register; their maps are 16, routed nowhere
    FOR  ${source}  IN  5  40  66
        Set Source                  ${source}  true
    END
    Source Levels Should Be         ${{ 1 << 5 }}  ${{ 1 << (40 - 32) }}  ${{ 1 << (66 - 64) }}
    # The status registers are read-only
    FOR  ${status}  IN  ${PRO_INTR_STATUS_0}  ${APP_INTR_STATUS_0}
        Write Register              ${status}  0
    END
    Source Levels Should Be         ${{ 1 << 5 }}  ${{ 1 << (40 - 32) }}  ${{ 1 << (66 - 64) }}
    FOR  ${source}  IN  5  40  66
        Set Source                  ${source}  false
    END
    Source Levels Should Be         0  0  0

Should Copy Mapped Flash Pages Into The Cache Windows
    Create Machine
    Fill Flash Word                 0x30000  0x11223344
    Fill Flash Word                 0x3FFFC  0x55667788
    Fill Flash Word                 0x40000  0x99AABBCC
    # The cache is disabled after a reset: a written entry copies nothing yet
    Write MMU Entry                 0  3
    Bus Word Should Be Equal        ${DROM}  0
    # Enabling the cache copies the page of every valid entry
    Enable Cache
    Bus Word Should Be Equal        ${DROM}  0x11223344
    Bus Word Should Be Equal        ${{ ${DROM} + 0xFFFC }}  0x55667788
    # With the cache enabled an entry copies its page when it is written, into DROM0 or the instruction space
    Write MMU Entry                 2  4
    Bus Word Should Be Equal        ${{ ${DROM} + 0x20000 }}  0x99AABBCC
    Write MMU Entry                 ${IROM_ENTRY}  4
    Bus Word Should Be Equal        ${IROM}  0x99AABBCC

Should Not Copy The Page Of An Invalid Entry
    Create Machine
    Fill Flash Word                 0x30000  0x11223344
    Enable Cache
    # An entry holds 9 bits; with bit 8 set it is invalid
    Write MMU Entry                 1  0xFFFFFF03
    MMU Entry Should Be Equal       1  ${{ ${MMU_INVALID} | 3 }}
    Bus Word Should Be Equal        ${{ ${DROM} + 0x10000 }}  0
    Flush Cache
    Bus Word Should Be Equal        ${{ ${DROM} + 0x10000 }}  0
    # The APP CPU's table is storage
    Write MMU Entry                 0  3  ${APP_MMU_TABLE}
    MMU Entry Should Be Equal       0  3  ${APP_MMU_TABLE}
    Bus Word Should Be Equal        ${DROM}  0

Should Copy A Page Again After The Flash Programs Or Erases It
    Create Machine
    Fill Flash Word                 0x70000  0x5A5AA5A5
    Enable Cache
    Write MMU Entry                 2  7
    Bus Word Should Be Equal        ${{ ${DROM} + 0x20000 }}  0x5A5AA5A5
    # The rest of the page reads erased
    Bus Word Should Be Equal        ${{ ${DROM} + 0x2FFFC }}  0xFFFFFFFF

    # The window keeps the old copy until the cache is flushed
    Program Flash Word              0x7FFFC  0x12345678
    Bus Word Should Be Equal        ${{ ${DROM} + 0x2FFFC }}  0xFFFFFFFF
    Flush Cache
    Bus Word Should Be Equal        ${{ ${DROM} + 0x2FFFC }}  0x12345678

    Erase Flash Sector              0x7F000
    Bus Word Should Be Equal        ${{ ${DROM} + 0x2FFFC }}  0x12345678
    Flush Cache
    Bus Word Should Be Equal        ${{ ${DROM} + 0x2FFFC }}  0xFFFFFFFF
    Bus Word Should Be Equal        ${{ ${DROM} + 0x20000 }}  0x5A5AA5A5

    # Writing the entry again copies the page as well
    Program Flash Word              0x70000  0x0BADF00D
    Bus Word Should Be Equal        ${{ ${DROM} + 0x20000 }}  0x5A5AA5A5
    Write MMU Entry                 2  7
    Bus Word Should Be Equal        ${{ ${DROM} + 0x20000 }}  0x0BADF00D

Should Copy A Page Programmed While Its Entry Was Invalid
    Create Machine
    Fill Flash Word                 0x30000  0x11223344
    Enable Cache
    Write MMU Entry                 0  3
    Bus Word Should Be Equal        ${DROM}  0x11223344
    Write MMU Entry                 0  ${MMU_INVALID}
    Program Flash Word              0x30000  0x55667788
    Flush Cache
    Write MMU Entry                 0  3
    Bus Word Should Be Equal        ${DROM}  0x55667788

Should Report The Cache Idle And Complete Flushes At Once
    Create Machine
    # The ROM's Cache_Read_Enable waits for CACHE_STATE to read idle
    Register Should Be Equal        ${PRO_DCACHE_DBUG0}  ${CACHE_STATE_IDLE}
    Register Should Be Equal        ${APP_DCACHE_DBUG0}  ${CACHE_STATE_IDLE}
    FOR  ${control}  IN  ${PRO_CACHE_CTRL}  ${APP_CACHE_CTRL}
        Register Should Be Equal    ${control}  ${CACHE_FLUSH_ENA}
        Write Register              ${control}  0
        Write Register              ${control}  ${CACHE_FLUSH_ENA}
        Register Should Be Equal    ${control}  ${CACHE_FLUSH_DONE}
    END

Should Reset A Block When Its Reset Bit Is Set
    Create Machine
    FOR  ${uart}  IN  uart0  uart1
        Execute Command             ${uart} WriteDoubleWord ${UART_INT_ENA} 1
    END
    # A write without a block's bit leaves the block alone
    Write Register                  ${PERIP_RST_EN}  0
    UART Interrupt Enable Should Be Equal  uart0  1
    UART Interrupt Enable Should Be Equal  uart1  1

    # As ESP-IDF pulses a reset bit: set, then cleared; the register itself is storage
    Write Register                  ${PERIP_RST_EN}  ${UART_RST}
    Register Should Be Equal        ${PERIP_RST_EN}  ${UART_RST}
    Write Register                  ${PERIP_RST_EN}  0
    UART Interrupt Enable Should Be Equal  uart0  0
    UART Interrupt Enable Should Be Equal  uart1  1

    Write Register                  ${PERIP_RST_EN}  ${UART1_RST}
    Write Register                  ${PERIP_RST_EN}  0
    UART Interrupt Enable Should Be Equal  uart1  0

    # EMAC_RST with nothing at the address of the Ethernet MAC
    Write Register                  ${CORE_RST_EN}  ${EMAC_RST}
    Register Should Be Equal        ${CORE_RST_EN}  ${EMAC_RST}

Machine Reset Should Restore The Reset State
    Create Machine
    Fill Flash Word                 0x30000  0x11223344
    Enable Cache
    Write MMU Entry                 0  3
    Map Source                      ${PRO_MAC_INTR_MAP}  ${UART0_SOURCE}  3
    Set Source                      ${UART0_SOURCE}  true
    Write Register                  ${CPU_INTR_FROM_CPU_0}  1
    Write Register                  ${PERIP_CLK_EN}  0
    Write Register                  ${IMMU_TABLE5}  0
    CPU Interrupts Should Be        PRO3

    Execute Command                 machine Reset
    CPU Interrupts Should Be
    Source Levels Should Be         0  0  0
    Register Should Be Equal        ${{ ${PRO_MAC_INTR_MAP} + 4 * ${UART0_SOURCE} }}  ${MAP_RESET_VALUE}
    Register Should Be Equal        ${CPU_INTR_FROM_CPU_0}  0
    MMU Entry Should Be Equal       0  ${MMU_INVALID}
    Register Should Be Equal        ${PRO_CACHE_CTRL}  ${CACHE_FLUSH_ENA}
    # The reset values of soc/dport_reg.h
    Register Should Be Equal        ${PERIP_CLK_EN}  0xF9C1E06F
    Register Should Be Equal        ${IMMU_TABLE5}  5
    Register Should Be Equal        ${DATE}  0x1605190

    # The copies are forgotten: the page, changed behind the cache's back, is copied again when it is mapped again
    Fill Flash Word                 0x30000  0x55667788
    Enable Cache
    Write MMU Entry                 0  3
    Bus Word Should Be Equal        ${DROM}  0x55667788
