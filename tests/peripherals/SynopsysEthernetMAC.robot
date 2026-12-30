*** Variables ***
${ETHERNET}                         sysbus.ethernet

# Registers of the MAC and its DMA (RM0090, "Ethernet register descriptions")
${MACCR}                            0x40028000
${DMABMR}                           0x40029000
${DMARDLAR}                         0x4002900C
${DMATDLAR}                         0x40029010
${DMASR}                            0x40029014
${DMAOMR}                           0x40029018
${DMAIER}                           0x4002901C
${DMACHTDR}                         0x40029048
${DMACHRDR}                         0x4002904C

# Bits of MACCR, DMABMR, DMAOMR, DMASR and DMAIER
${MACCR_RE}                         0x4
${MACCR_TE}                         0x8
${DMABMR_SR}                        0x1
${DMAOMR_SR}                        0x2
${DMAOMR_ST}                        0x2000
${DMASR_RS}                         0x40
${DMASR_RBUS}                       0x80
${DMASR_NIS}                        0x10000
${DMAIER_RIE}                       0x40
${DMAIER_NISE}                      0x10000

# Normal descriptors of the STM32F version: RDES0, RDES1, TDES0 and TDES1
${OWN}                              0x80000000
${RDES0_ES}                         0x8000
${RDES0_DE}                         0x4000
${RDES0_FS}                         0x200
${RDES0_LS}                         0x100
${RDES0_FL_SHIFT}                   16
${RDES0_FL_MASK}                    0x3FFF0000
${RDES1_RCH}                        0x4000
${TDES0_LS}                         0x20000000
${TDES0_FS}                         0x10000000
${TDES0_TCH}                        0x100000

# Chained descriptors of 4 words and a buffer of 512 bytes each
${DESCRIPTOR_SIZE}                  16
${BUFFER_SIZE}                      512
${RX_DESCRIPTORS}                   0x20000000
${TX_DESCRIPTORS}                   0x20000400
${RX_BUFFERS}                       0x20001000
${TX_BUFFER}                        0x20004000

${PLATFORM}=     SEPARATOR=\n
...              """
...              mem: Memory.MappedMemory @ sysbus 0x20000000
...              ${SPACE*4}size: 0x10000
...
...              ethernet: Network.SynopsysEthernetMAC @ sysbus 0x40028000
...              """

*** Keywords ***
Create Machine
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString ${PLATFORM}
    Execute Command                 emulation SetGlobalAdvanceImmediately True
    Create Network Interface Tester  ${ETHERNET}
    Execute Command                 sysbus WriteDoubleWord ${MACCR} ${{ ${MACCR_RE} | ${MACCR_TE} }}

Read Word
    [Arguments]                     ${address}
    ${value}=  Execute Command      sysbus ReadDoubleWord ${address}
    ${value}=  Convert To Integer   ${value}
    RETURN                          ${value}

Word Should Be Equal
    [Arguments]                     ${address}  ${expected}
    ${value}=  Read Word            ${address}
    Should Be Equal                 ${{ hex(${value}) }}  ${{ hex(${expected}) }}

Receive Descriptor Address
    [Arguments]                     ${index}
    RETURN                          ${{ ${RX_DESCRIPTORS} + ${index} * ${DESCRIPTOR_SIZE} }}

Set Up Receive Ring
    [Documentation]                 A ring of chained receive descriptors with a buffer each, RDES0 of each set to its
    ...                             status, and the receive DMA started at the first descriptor
    [Arguments]                     @{statuses}
    ${count}=  Get Length           ${statuses}
    FOR  ${index}  IN RANGE  ${count}
        ${descriptor}=  Receive Descriptor Address  ${index}
        ${next}=  Receive Descriptor Address  ${{ (${index} + 1) % ${count} }}
        Execute Command             sysbus WriteDoubleWord ${descriptor} ${statuses}[${index}]
        Execute Command             sysbus WriteDoubleWord ${{ ${descriptor} + 4 }} ${{ ${RDES1_RCH} | ${BUFFER_SIZE} }}
        Execute Command             sysbus WriteDoubleWord ${{ ${descriptor} + 8 }} ${{ ${RX_BUFFERS} + ${index} * ${BUFFER_SIZE} }}
        Execute Command             sysbus WriteDoubleWord ${{ ${descriptor} + 12 }} ${next}
    END
    Execute Command                 sysbus WriteDoubleWord ${DMARDLAR} ${RX_DESCRIPTORS}
    Execute Command                 sysbus WriteDoubleWord ${DMAOMR} ${DMAOMR_SR}

Receive Frame
    [Documentation]                 A broadcast frame of the given length without a CRC, whose payload bytes count up
    ...                             from 0; the frame length the DMA reports is this length
    [Arguments]                     ${length}
    Send Frame                      ${{ 'ff' * 6 + '020000000001' + '88b5' + bytes(i & 0xFF for i in range(${length} - 14)).hex() }}
    Execute Command                 emulation RunFor "0.0001"

Status
    [Arguments]                     ${first}=False  ${last}=False  ${length}=0  ${error}=False
    RETURN                          ${{ (${RDES0_FS} if ${first} else 0) | (${RDES0_LS} if ${last} else 0) | (${length} << ${RDES0_FL_SHIFT}) | ((${RDES0_ES} | ${RDES0_DE}) if ${error} else 0) }}

Descriptor Status Should Be
    [Arguments]                     ${index}  ${expected}
    ${descriptor}=  Receive Descriptor Address  ${index}
    Word Should Be Equal            ${descriptor}  ${expected}

IRQ Should Be
    [Arguments]                     ${expected}
    ${irq}=  Execute Command        ${ETHERNET} IRQ IsSet
    Should Be Equal As Strings      ${irq.strip()}  ${expected}

Raise Receive Interrupt
    Execute Command                 sysbus WriteDoubleWord ${DMAIER} ${{ ${DMAIER_RIE} | ${DMAIER_NISE} }}
    Set Up Receive Ring             ${OWN}
    Receive Frame                   100
    Word Should Be Equal            ${DMASR}  ${{ ${DMASR_RS} | ${DMASR_NIS} }}
    IRQ Should Be                   True

*** Test Cases ***
Should Write The Whole Status Word Of A Receive Descriptor
    Create Machine
    # Descriptors given back the way ESP-IDF's driver does it, by setting OWN alone: each still holds the status of a
    # frame of 100 bytes it held whole, the third one of a frame with errors
    ${stale}=  Status               first=True  last=True  length=100
    Set Up Receive Ring             ${{ ${OWN} | ${stale} }}  ${{ ${OWN} | ${stale} }}  ${{ ${OWN} | ${RDES0_ES} | ${RDES0_DE} | ${stale} }}

    Receive Frame                   1000
    ${first}=  Status               first=True  length=512
    ${last}=  Status                last=True  length=1000
    Descriptor Status Should Be     0  ${first}
    Descriptor Status Should Be     1  ${last}
    Descriptor Status Should Be     2  ${{ ${OWN} | ${RDES0_ES} | ${RDES0_DE} | ${stale} }}
    Word Should Be Equal            ${DMASR}  ${DMASR_RS}
    # The frame continues in the second buffer from its byte 512
    Word Should Be Equal            ${RX_BUFFERS}  0xFFFFFFFF
    Word Should Be Equal            ${{ ${RX_BUFFERS} + ${BUFFER_SIZE} }}  0xF5F4F3F2

    # A frame that fits in one descriptor
    Receive Frame                   100
    ${whole}=  Status               first=True  last=True  length=100
    Descriptor Status Should Be     2  ${whole}

Should Clear The Errors Of A Truncated Frame From Its Descriptor
    Create Machine
    Set Up Receive Ring             ${OWN}  0  0

    # The frame needs two descriptors, the DMA owns one: the frame is truncated and the descriptor closed as its last
    # with a descriptor error
    Receive Frame                   1000
    ${descriptor}=  Receive Descriptor Address  0
    ${truncated}=  Read Word        ${descriptor}
    ${error}=  Status               first=True  last=True  error=True
    Should Be Equal                 ${{ hex(${truncated} & ~${RDES0_FL_MASK}) }}  ${{ hex(${error}) }}
    Word Should Be Equal            ${DMASR}  ${DMASR_RBUS}

    # The host gives back the truncated frame's descriptor by setting OWN alone, and two more; the DMA goes on from
    # the second descriptor
    Execute Command                 sysbus WriteDoubleWord ${descriptor} ${{ ${truncated} | ${OWN} }}
    ${second}=  Receive Descriptor Address  1
    ${third}=  Receive Descriptor Address  2
    Execute Command                 sysbus WriteDoubleWord ${second} ${OWN}
    Execute Command                 sysbus WriteDoubleWord ${third} ${OWN}
    Receive Frame                   100
    Receive Frame                   100
    Receive Frame                   100
    ${whole}=  Status               first=True  last=True  length=100
    Descriptor Status Should Be     1  ${whole}
    Descriptor Status Should Be     2  ${whole}
    Descriptor Status Should Be     0  ${whole}

Should Lower IRQ On Machine Reset
    Create Machine
    Raise Receive Interrupt

    Execute Command                 machine Reset
    Word Should Be Equal            ${DMASR}  0
    Word Should Be Equal            ${DMAIER}  0
    IRQ Should Be                   False

Should Lower IRQ On Software Reset
    Create Machine
    Raise Receive Interrupt

    Execute Command                 sysbus WriteDoubleWord ${DMABMR} ${DMABMR_SR}
    Word Should Be Equal            ${DMASR}  0
    Word Should Be Equal            ${DMAIER}  0
    IRQ Should Be                   False

Should Show The Current Descriptors In DMACHTDR And DMACHRDR
    Create Machine
    Execute Command                 sysbus WriteDoubleWord ${DMATDLAR} ${TX_DESCRIPTORS}
    Set Up Receive Ring             ${OWN}  ${OWN}
    ${second}=  Receive Descriptor Address  1
    Word Should Be Equal            ${DMACHRDR}  ${RX_DESCRIPTORS}

    Receive Frame                   100
    Word Should Be Equal            ${DMACHRDR}  ${second}

    # One frame in a chained transmit descriptor; the next one belongs to the host
    ${next}=  Set Variable          ${{ ${TX_DESCRIPTORS} + ${DESCRIPTOR_SIZE} }}
    Execute Command                 sysbus WriteDoubleWord ${TX_DESCRIPTORS} ${{ ${OWN} | ${TDES0_FS} | ${TDES0_LS} | ${TDES0_TCH} }}
    Execute Command                 sysbus WriteDoubleWord ${{ ${TX_DESCRIPTORS} + 4 }} 100
    Execute Command                 sysbus WriteDoubleWord ${{ ${TX_DESCRIPTORS} + 8 }} ${TX_BUFFER}
    Execute Command                 sysbus WriteDoubleWord ${{ ${TX_DESCRIPTORS} + 12 }} ${next}
    Execute Command                 sysbus WriteDoubleWord ${next} 0
    Execute Command                 sysbus WriteDoubleWord ${DMAOMR} ${{ ${DMAOMR_SR} | ${DMAOMR_ST} }}
    # Timeout 0: the frame is sent by the write above, and a virtual time timeout never expires with the emulation paused
    Wait For Outgoing Packet        0
    Word Should Be Equal            ${DMACHTDR}  ${next}
    Word Should Be Equal            ${DMACHRDR}  ${second}
