*** Variables ***
${MCR}          0x400A0000
${MSR}          0x400A0004
${ISR}          0x400A0010
${CTR0}         0x400A0094
${CTR1}         0x400A0098
${NCMR0}        0x400A00A4
${NCMR1}        0x400A00A8
${JCMR0}        0x400A00B4
${STCR2}        0x400A0344
${STSR1}        0x400A0350

${TEST_PLATFORM}                    SEPARATOR=\n
...                                 """
...                                 cpu: CPU.CortexM @ sysbus
...                                 ${SPACE*4}cpuType: "cortex-m7"
...                                 ${SPACE*4}nvic: nvic
...                                 nvic: IRQControllers.NVIC @ sysbus 0xE000E000
...                                 ${SPACE*4}-> cpu@0
...                                 sram: Memory.MappedMemory @ sysbus 0x20400000
...                                 ${SPACE*4}size: 0x10000
...                                 adc0: Analog.S32K3XX_ADC @ sysbus 0x400A0000
...                                 ${SPACE*4}vrefH: 3.3
...                                 ${SPACE*4}EndOfConversionIRQ -> nvic@0
...                                 ${SPACE*4}WatchdogIRQ -> nvic@1
...                                 ${SPACE*4}ErrorIRQ -> nvic@2
...                                 adc1: Analog.S32K3XX_ADC @ sysbus 0x400A4000
...                                 ${SPACE*4}vrefH: 3.3
...                                 """

*** Keywords ***
Create Machine
    Execute Command             mach create
    Execute Command             machine LoadPlatformDescriptionFromString ${TEST_PLATFORM}
    Execute Command             cpu IsHalted true
    # 7.2 MHz with default timing (22 sample + 48 compare + 2) gives one conversion every 10 us
    Execute Command             adc0 Frequency 7200000
    Execute Command             adc1 Frequency 7200000
    Execute Command             logLevel -1 adc0
    Execute Command             logLevel -1 adc1

Write
    [Arguments]    ${address}    ${value}
    Execute Command             sysbus WriteDoubleWord ${address} ${value}

Bit Should Be
    [Arguments]    ${address}    ${bit}    ${expected}
    ${raw}=                     Execute Command    sysbus ReadDoubleWord ${address}
    ${value}=                   Evaluate    (int($raw.strip(), 16) >> ${bit}) & 1
    Should Be Equal As Integers    ${value}    ${expected}

Run For Us
    [Arguments]    ${us}
    ${seconds}=                 Evaluate    "%.6f" % (${us} / 1e6)
    Execute Command             emulation RunFor "${seconds}"

*** Test Cases ***
Sanity Normal One-Shot Chain Completes
    Create Machine
    Write    ${NCMR0}    0x3
    Write    ${MCR}      0x0
    Write    ${MCR}      0x01000000
    Run For Us    50
    Bit Should Be    ${ISR}    0    1
    Bit Should Be    0x400A0100    19    1

Sanity Injected Chain Completes
    Create Machine
    Write    ${JCMR0}    0x3
    Write    ${MCR}      0x0
    Write    ${MCR}      0x00100000
    Run For Us    50
    Bit Should Be    ${ISR}    2    1

Sanity First SERR Raises Error IRQ
    Create Machine
    Write    ${STCR2}    0x04008004
    ${state}=    Execute Command    adc0 ErrorIRQ
    Should Not Contain    ${state}    unset

NSTART Ignored In Power Down Should Not Block Later Starts
    # RM 61.6.2.2: in one-shot mode MCR[NSTART] resets to 0 automatically after writing 1
    Create Machine
    Write    ${NCMR0}    0x1
    Write    ${MCR}      0x01000001
    # read-modify-write power up, like the RTD does with MCR &= ~PWDN
    ${mcr_value}=    Execute Command    sysbus ReadDoubleWord ${MCR}
    ${mcr_value}=    Evaluate    int($mcr.strip(), 16) & ~1
    Write    ${MCR}      ${mcr_value}
    Write    ${MCR}      0x01000000
    Run For Us    50
    Bit Should Be    ${ISR}    0    1

JSTART Ignored In Power Down Should Not Block Later Starts
    Create Machine
    Write    ${JCMR0}    0x1
    Write    ${MCR}      0x00100001
    Write    ${MCR}      0x0
    Write    ${MCR}      0x00100000
    Run For Us    50
    Bit Should Be    ${ISR}    2    1

JSTART During Injected Chain Should Queue A New Chain
    # RM 61.6.2.2: if an injected conversion is ongoing, JSTART remains 1 until the next injected chain starts
    Create Machine
    Write    ${JCMR0}    0x3
    Write    ${MCR}      0x0
    Write    ${MCR}      0x00100000
    Run For Us    15
    Write    ${MCR}      0x00100000
    # the first 2-channel chain is over by now, the second one is not
    Run For Us    20
    Bit Should Be    ${ISR}    2    1

SERR Should Raise Error IRQ Every Time
    Create Machine
    # MSKERR_C | FMA_C | SERR
    Write    ${STCR2}    0x04008004
    ${state}=    Execute Command    adc0 ErrorIRQ
    Should Contain    ${state}    set
    Should Not Contain    ${state}    unset
    Write    ${STSR1}    0x0000B800
    ${state}=    Execute Command    adc0 ErrorIRQ
    Should Contain    ${state}    unset
    Write    ${STCR2}    0x04008004
    ${state}=    Execute Command    adc0 ErrorIRQ
    Should Not Contain    ${state}    unset

Standard And Precision Channels With Equal INPSAMP Should Take Equal Time
    # RM 61.6.2.24: CTR1[INPSAMP] is effectively an 8-bit field sharing bit 0 with TSENSOR_SEL
    Create Machine
    Write    ${CTR0}      0xFE
    Write    ${NCMR0}     0x1
    Write    ${MCR}       0x0
    Write    0x400A4098    0xFE
    Write    0x400A40A8    0x1
    Write    0x400A4000       0x0
    Write    ${MCR}       0x01000000
    Write    0x400A4000       0x01000000
    FOR    ${i}    IN RANGE    200
        Run For Us    5
        ${raw}=    Execute Command    sysbus ReadDoubleWord 0x400A4010
        ${done}=    Evaluate    int($raw.strip(), 16) & 1
        Exit For Loop If    ${done}
    END
    Should Be Equal As Integers    ${done}    1
    Bit Should Be    ${ISR}    0    1

Start With No Channels Should Set ECH
    # RM 61.3.4.2: with no channel selected in NCMRn a start sets ISR[ECH] immediately
    Create Machine
    Write    ${MCR}      0x0
    Write    ${MCR}      0x01000000
    Run For Us    50
    Bit Should Be    ${ISR}    0    1

ABORTCHAIN In Scan Mode Should Start A New Chain
    # RM 61.3.7: in Scan mode, a new chain is started after ABORTCHAIN
    Create Machine
    Write    ${NCMR0}    0x3
    Write    ${MCR}      0x0
    Write    ${MCR}      0x21000000
    Run For Us    15
    Write    ${MCR}      0x21000080
    Run For Us    50
    Bit Should Be    ${MCR}    24    1
    Bit Should Be    ${MSR}    24    1
