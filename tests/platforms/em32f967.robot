*** Variables ***
${IRQ_ELF}                  @https://dl.antmicro.com/projects/renode/em32f967--zephyr-shell_spi_irq.elf-s_994520-d9fd9eae19fb8ff4319d026bad30f9a0e58c361e
${POLLING_ELF}              @https://dl.antmicro.com/projects/renode/em32f967--zephyr-shell_spi_pooling.elf-s_991748-707984ed87c1588645f75eda5333d15c73df7e2d
${TX_DIGIT_1}        1
${TX_DIGIT_2}        2
${TX_DIGIT_3}        3
${RX_DIGIT_1}        a
${RX_DIGIT_2}        b
${RX_DIGIT_3}        c
${PROMPT}                   uart:~$
${UART}                     sysbus.uart1
${TRNG_ELF}                 @https://dl.antmicro.com/projects/renode/em32f967--zephyr-shell_trng.elf-s_983044-a0ea46013daf4d708b76db8418d57a4b349ee03a


*** Keywords ***
Boot SPI Shell
    [Arguments]             ${elf}
    Execute Command         $bin=${elf}
    Execute Command         include @scripts/single-node/em32f967.resc

    # Add a spi dummy slave
    Execute Command         machine LoadPlatformDescriptionFromString "spiTarget: Mocks.DummySPISlave @ spi2"
    Create Log Tester       10
    Create Terminal Tester  ${UART}
    Execute Command         logLevel 0 spi2.spiTarget
    Execute Command         spi2.spiTarget EnqueueValue 0x${RX_DIGIT_1}
    Execute Command         spi2.spiTarget EnqueueValue 0x${RX_DIGIT_2}
    Execute Command         spi2.spiTarget EnqueueValue 0x${RX_DIGIT_3}

    # Characters are written with delay to avoid receive fifo overrun caused by echoing
    Write Char Delay        0.02
    Wait For Line On Uart   Hello World!

Run SPI Transfer
    Wait For Prompt On Uart   ${PROMPT}
    Write Line To Uart      spi transceive spi2 0x${TX_DIGIT_1} 0x${TX_DIGIT_2} 0x${TX_DIGIT_3}  waitForEcho=false
    Wait For Line On Uart   TX:
    Wait For Line On Uart   00000000: 0${TX_DIGIT_1} 0${TX_DIGIT_2} 0${TX_DIGIT_3}
    Wait For Line On Uart   RX:
    Wait For Line On Uart   00000000: 0${RX_DIGIT_1} 0${RX_DIGIT_2} 0${RX_DIGIT_3}
    Wait For Log Entry      spi2.spiTarget: Data received: 0x${TX_DIGIT_1} (idx: 0)
    Wait For Log Entry      spi2.spiTarget: Data received: 0x${TX_DIGIT_2} (idx: 1)
    Wait For Log Entry      spi2.spiTarget: Data received: 0x${TX_DIGIT_3} (idx: 2)

*** Test Cases ***
Should Complete Interrupt-Based SPI Transfer
    Boot SPI Shell          ${IRQ_ELF}
    Run SPI Transfer

# Should Complete Interrupt-Based SPI Transfer
Should Complete Polling SPI Transfer
    Boot SPI Shell          ${POLLING_ELF}
    Run SPI Transfer

Should Print Requested Number Of Random Bytes
    Execute Command         $bin=@${TRNG_ELF}
    Execute Command         include @scripts/single-node/em32f967.resc
    Create Terminal Tester  ${UART}

    Wait For Prompt On Uart  ${PROMPT}
    Write Line To Uart      trng trng0 1
    Wait For Line On Uart   ^[0-9a-f]{2}$    treatAsRegex=true

    Wait For Prompt On Uart  ${PROMPT}
    Write Line To Uart      trng trng0 33
    Wait For Line On Uart   ^[0-9a-f]{66}$    treatAsRegex=true
