*** Variables ***
# Registers of a UART of the ESP32-S3 (ESP-IDF components/soc/esp32s3/register/soc/uart_reg.h)
${FIFO}                             0x00
${INT_RAW}                          0x04
${INT_ST}                           0x08
${INT_ENA}                          0x0C
${INT_CLR}                          0x10
${STATUS}                           0x1C
${CONF1}                            0x24
${MEM_CONF}                         0x60

# Bits of INT_RAW, INT_ST, INT_ENA and INT_CLR
${RXFIFO_FULL}                      0x1
${TXFIFO_EMPTY}                     0x2
${RXFIFO_TOUT}                      0x100
${TX_DONE}                          0x4000
${ALL_INTERRUPTS}                   0xFFFFF

# Fields of CONF1, STATUS and MEM_CONF
${TXFIFO_EMPTY_THRHD_SHIFT}         10
${RX_TOUT_EN}                       0x800000
${TXFIFO_CNT_SHIFT}                 16
${FIFO_CNT_MASK}                    0x3FF
${RX_TOUT_THRHD_SHIFT}              17
${CONF1_RESET}                      0x18060
${MEM_CONF_RESET}                   0x140012

# What ESP-IDF's driver sets: 10 symbols of 10 bits for 8N1 (uart_hal_set_rx_timeout()). At the model's 115200
# baud 100 bit times are 868 us.
${RX_TOUT_THRHD}                    100

*** Keywords ***
Create Machine
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString "uart0: UART.ESP32_UART @ sysbus 0x60000000"
    Execute Command                 emulation SetGlobalAdvanceImmediately True

Write Register
    [Arguments]                     ${offset}  ${value}
    Execute Command                 uart0 WriteDoubleWord ${offset} ${value}

Read Register
    [Arguments]                     ${offset}
    ${value}=  Execute Command      uart0 ReadDoubleWord ${offset}
    ${value}=  Convert To Integer   ${value}
    RETURN                          ${value}

Register Should Be Equal
    [Arguments]                     ${offset}  ${expected}
    ${value}=  Read Register        ${offset}
    Should Be Equal As Integers     ${value}  ${expected}

Set CONF1
    [Arguments]                     ${full_thrhd}  ${empty_thrhd}  ${tout_en}=False
    Write Register                  ${CONF1}  ${{ ${full_thrhd} | (${empty_thrhd} << ${TXFIFO_EMPTY_THRHD_SHIFT}) | (${RX_TOUT_EN} if ${tout_en} else 0) }}

Set Receiver Timeout
    [Arguments]                     ${bit_times}
    ${value}=  Read Register        ${MEM_CONF}
    Write Register                  ${MEM_CONF}  ${{ (${value} & ~(${FIFO_CNT_MASK} << ${RX_TOUT_THRHD_SHIFT})) | (${bit_times} << ${RX_TOUT_THRHD_SHIFT}) }}

Receive Bytes
    [Arguments]                     ${count}
    FOR  ${i}  IN RANGE  ${count}
        Execute Command             uart0 WriteChar ${{ 0x41 + ${i} }}
    END

Interrupts Should Be
    [Arguments]                     ${raw}  ${st}
    Register Should Be Equal        ${INT_RAW}  ${raw}
    Register Should Be Equal        ${INT_ST}  ${st}
    # A level: high exactly while INT_ST is not 0
    ${irq}=  Execute Command        uart0 IRQ IsSet
    Should Be Equal As Strings      ${irq.strip()}  ${{ ${st} != 0 }}

FIFO Counts Should Be
    [Arguments]                     ${rx}  ${tx}=0
    ${value}=  Read Register        ${STATUS}
    Should Be Equal As Integers     ${{ ${value} & ${FIFO_CNT_MASK} }}  ${rx}
    Should Be Equal As Integers     ${{ (${value} >> ${TXFIFO_CNT_SHIFT}) & ${FIFO_CNT_MASK} }}  ${tx}

*** Test Cases ***
Should Hold Reset Values
    Create Machine
    # TXFIFO_EMPTY is raised: the transmit FIFO is empty and TXFIFO_EMPTY_THRHD is 0x60
    Interrupts Should Be            raw=${TXFIFO_EMPTY}  st=0
    Register Should Be Equal        ${INT_ENA}  0
    Register Should Be Equal        ${CONF1}  ${CONF1_RESET}
    Register Should Be Equal        ${MEM_CONF}  ${MEM_CONF_RESET}
    FIFO Counts Should Be           rx=0  tx=0

RXFIFO_FULL Should Be Raised While The Receive FIFO Holds More Than RXFIFO_FULL_THRHD
    Create Machine
    Set CONF1                       full_thrhd=3  empty_thrhd=0
    Write Register                  ${INT_CLR}  ${ALL_INTERRUPTS}
    Write Register                  ${INT_ENA}  ${RXFIFO_FULL}

    Receive Bytes                   3
    FIFO Counts Should Be           rx=3
    Interrupts Should Be            raw=0  st=0

    Receive Bytes                   1
    FIFO Counts Should Be           rx=4
    Interrupts Should Be            raw=${RXFIFO_FULL}  st=${RXFIFO_FULL}

    # Raised again at once while the FIFO holds more than the threshold
    Write Register                  ${INT_CLR}  ${RXFIFO_FULL}
    Interrupts Should Be            raw=${RXFIFO_FULL}  st=${RXFIFO_FULL}

    Register Should Be Equal        ${FIFO}  0x41
    FIFO Counts Should Be           rx=3
    Interrupts Should Be            raw=${RXFIFO_FULL}  st=${RXFIFO_FULL}
    Write Register                  ${INT_CLR}  ${RXFIFO_FULL}
    Interrupts Should Be            raw=0  st=0

    # A lower threshold applies at once
    Set CONF1                       full_thrhd=2  empty_thrhd=0
    Interrupts Should Be            raw=${RXFIFO_FULL}  st=${RXFIFO_FULL}

TXFIFO_EMPTY Should Be Raised While The Transmit FIFO Holds Fewer Bytes Than TXFIFO_EMPTY_THRHD
    Create Machine
    Set CONF1                       full_thrhd=0x60  empty_thrhd=0
    Write Register                  ${INT_CLR}  ${ALL_INTERRUPTS}
    Write Register                  ${INT_ENA}  ${TXFIFO_EMPTY}
    Interrupts Should Be            raw=0  st=0

    Set CONF1                       full_thrhd=0x60  empty_thrhd=1
    Interrupts Should Be            raw=${TXFIFO_EMPTY}  st=${TXFIFO_EMPTY}
    Write Register                  ${INT_CLR}  ${TXFIFO_EMPTY}
    Interrupts Should Be            raw=${TXFIFO_EMPTY}  st=${TXFIFO_EMPTY}

    # Transmission is immediate: the transmit FIFO stays empty
    Write Register                  ${FIFO}  0x41
    FIFO Counts Should Be           rx=0  tx=0
    Write Register                  ${INT_CLR}  ${ALL_INTERRUPTS}
    Interrupts Should Be            raw=${TXFIFO_EMPTY}  st=${TXFIFO_EMPTY}

    # As ESP-IDF's interrupt handler silences it when it has nothing more to send
    Write Register                  ${INT_ENA}  0
    Interrupts Should Be            raw=${TXFIFO_EMPTY}  st=0

    Set CONF1                       full_thrhd=0x60  empty_thrhd=0
    Write Register                  ${INT_CLR}  ${TXFIFO_EMPTY}
    Interrupts Should Be            raw=0  st=0

TX_DONE Should Be Raised By Each Transmitted Byte
    Create Machine
    Set CONF1                       full_thrhd=0x60  empty_thrhd=0
    Write Register                  ${INT_CLR}  ${ALL_INTERRUPTS}
    Write Register                  ${INT_ENA}  ${TX_DONE}
    Interrupts Should Be            raw=0  st=0

    Write Register                  ${FIFO}  0x41
    Interrupts Should Be            raw=${TX_DONE}  st=${TX_DONE}

    # Not raised again while the transmitter is idle
    Write Register                  ${INT_CLR}  ${TX_DONE}
    Interrupts Should Be            raw=0  st=0
    Execute Command                 emulation RunFor "0.001"
    Interrupts Should Be            raw=0  st=0

    Write Register                  ${FIFO}  0x42
    Interrupts Should Be            raw=${TX_DONE}  st=${TX_DONE}

RXFIFO_TOUT Should Be Raised After RX_TOUT_THRHD Bit Times Of Idle Receiver
    Create Machine
    Set CONF1                       full_thrhd=0x60  empty_thrhd=0  tout_en=True
    Set Receiver Timeout            ${RX_TOUT_THRHD}
    Write Register                  ${INT_CLR}  ${ALL_INTERRUPTS}
    Write Register                  ${INT_ENA}  ${RXFIFO_TOUT}

    Receive Bytes                   1
    Execute Command                 emulation RunFor "0.00086"
    Interrupts Should Be            raw=0  st=0
    Execute Command                 emulation RunFor "0.00002"
    Interrupts Should Be            raw=${RXFIFO_TOUT}  st=${RXFIFO_TOUT}

    # Once per idle period
    Write Register                  ${INT_CLR}  ${RXFIFO_TOUT}
    Interrupts Should Be            raw=0  st=0
    Execute Command                 emulation RunFor "0.002"
    Interrupts Should Be            raw=0  st=0

    # Every received byte starts the idle time anew
    Receive Bytes                   1
    Execute Command                 emulation RunFor "0.0005"
    Receive Bytes                   1
    Execute Command                 emulation RunFor "0.0005"
    Interrupts Should Be            raw=0  st=0
    Execute Command                 emulation RunFor "0.00038"
    Interrupts Should Be            raw=${RXFIFO_TOUT}  st=${RXFIFO_TOUT}
    FIFO Counts Should Be           rx=3

RXFIFO_TOUT Should Need RX_TOUT_EN And Data In The Receive FIFO
    Create Machine
    Set CONF1                       full_thrhd=0x60  empty_thrhd=0
    Set Receiver Timeout            ${RX_TOUT_THRHD}
    Write Register                  ${INT_CLR}  ${ALL_INTERRUPTS}
    Write Register                  ${INT_ENA}  ${RXFIFO_TOUT}

    Receive Bytes                   1
    Execute Command                 emulation RunFor "0.002"
    Interrupts Should Be            raw=0  st=0
    Register Should Be Equal        ${FIFO}  0x41

    # Not with the receive FIFO read empty: ESP-IDF's driver leaves a byte in it when it wants the timeout
    Set CONF1                       full_thrhd=0x60  empty_thrhd=0  tout_en=True
    Receive Bytes                   1
    Register Should Be Equal        ${FIFO}  0x41
    Execute Command                 emulation RunFor "0.002"
    Interrupts Should Be            raw=0  st=0

    # RX_TOUT_EN cleared before the timeout
    Receive Bytes                   1
    Execute Command                 emulation RunFor "0.0005"
    Set CONF1                       full_thrhd=0x60  empty_thrhd=0
    Execute Command                 emulation RunFor "0.002"
    Interrupts Should Be            raw=0  st=0
    FIFO Counts Should Be           rx=1

INT_ST Should Show The Raw Interrupts INT_ENA Enables
    Create Machine
    Set CONF1                       full_thrhd=0  empty_thrhd=1
    Write Register                  ${INT_CLR}  ${ALL_INTERRUPTS}
    Receive Bytes                   1
    Write Register                  ${FIFO}  0x41
    ${raised}=  Evaluate            ${RXFIFO_FULL} | ${TXFIFO_EMPTY} | ${TX_DONE}
    Interrupts Should Be            raw=${raised}  st=0

    Write Register                  ${INT_ENA}  ${TX_DONE}
    Register Should Be Equal        ${INT_ENA}  ${TX_DONE}
    Interrupts Should Be            raw=${raised}  st=${TX_DONE}
    Write Register                  ${INT_ENA}  ${{ ${RXFIFO_FULL} | ${TXFIFO_EMPTY} }}
    Interrupts Should Be            raw=${raised}  st=${{ ${RXFIFO_FULL} | ${TXFIFO_EMPTY} }}

    # INT_RAW ignores writes, INT_CLR clears only the bits written
    Write Register                  ${INT_RAW}  0
    Interrupts Should Be            raw=${raised}  st=${{ ${RXFIFO_FULL} | ${TXFIFO_EMPTY} }}
    Write Register                  ${INT_CLR}  ${TX_DONE}
    Interrupts Should Be            raw=${{ ${RXFIFO_FULL} | ${TXFIFO_EMPTY} }}  st=${{ ${RXFIFO_FULL} | ${TXFIFO_EMPTY} }}

    Write Register                  ${INT_ENA}  0
    Interrupts Should Be            raw=${{ ${RXFIFO_FULL} | ${TXFIFO_EMPTY} }}  st=0

Machine Reset Should Clear The Interrupts And The Receive FIFO
    Create Machine
    Set CONF1                       full_thrhd=0  empty_thrhd=0  tout_en=True
    Set Receiver Timeout            ${RX_TOUT_THRHD}
    Write Register                  ${INT_CLR}  ${ALL_INTERRUPTS}
    Write Register                  ${INT_ENA}  ${{ ${RXFIFO_FULL} | ${TXFIFO_EMPTY} | ${RXFIFO_TOUT} | ${TX_DONE} }}
    Receive Bytes                   2
    Write Register                  ${FIFO}  0x41
    Execute Command                 emulation RunFor "0.001"
    ${raised}=  Evaluate            ${RXFIFO_FULL} | ${RXFIFO_TOUT} | ${TX_DONE}
    Interrupts Should Be            raw=${raised}  st=${raised}

    Execute Command                 machine Reset
    Interrupts Should Be            raw=${TXFIFO_EMPTY}  st=0
    Register Should Be Equal        ${INT_ENA}  0
    Register Should Be Equal        ${CONF1}  ${CONF1_RESET}
    Register Should Be Equal        ${MEM_CONF}  ${MEM_CONF_RESET}
    FIFO Counts Should Be           rx=0

    # TXFIFO_EMPTY of the reset state raises IRQ once enabled
    Write Register                  ${INT_ENA}  ${TXFIFO_EMPTY}
    Interrupts Should Be            raw=${TXFIFO_EMPTY}  st=${TXFIFO_EMPTY}
