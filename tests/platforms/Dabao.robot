*** Variables ***
${UART}                        sysbus.uart2
${URL}                         @https://dl.antmicro.com/projects/renode
${HELLO}                       ${URL}/dabao--zephyr-hello_world.elf-s_517668-4cf28d3bb1f8092ca0bd2b99cb179ca1fafc97d5
${BIO}                         ${URL}/dabao--zephyr-bio.elf-s_536696-e196e21bde51a369c5ba76054b1c1d909d8670be
${CRYPTO_AES}                  ${URL}/dabao--zephyr-crypto_aes.elf-s_996492-c816b82e2ffe432358482a63bcaff8043c2f9e29
${SPI_LOOPBACK}                ${URL}/dabao--zephyr-spi_loopback.elf-s_1093340-52802562afd0490f601338272a689ee3c30154b8
${COUNTER}                     ${URL}/dabao--zephyr-counter_basic_api.elf-s_2190868-31e861dc79a5c0ad52b04a68f2b10fdace176647
${GPIO}                        ${URL}/dabao--zephyr-gpio_basic_api.elf-s_2127776-93052f2852227e48a96745f64ff2175ebd5faa68
${SECP256R1}                   ${URL}/dabao--zephyr-secp256r1.elf-s_1143132-f160ee632dc48b874a263d4a4f82ac38e435edb6
${USB_CDC_ACM}                 ${URL}/dabao--zephyr-usb_cdc_acm.elf-s_2166160-558c3de45d1edd5b2c86e6f8fb98c34090485862

*** Keywords ***
Create Platform
    [Arguments]                 ${elf}  ${extra}=${EMPTY}
    Execute Command             using sysbus
    Execute Command             mach create
    Execute Command             machine LoadPlatformDescription @platforms/boards/dabao.repl
    IF  "${extra}" != "${EMPTY}"
        Execute Command             machine LoadPlatformDescriptionFromString "${extra}"
    END
    Execute Command             emulation SetGlobalQuantum "0.00001"
    Execute Command             sysbus LoadELF ${elf} false cpu
    ${console}=                 Create Terminal Tester      ${UART}
    RETURN                      ${console}

*** Test Cases ***
Should Run Zephyr Hello World
    Create Platform             ${HELLO}

    Wait For Line On Uart       Hello World! dabao/bao1x/vex

Should Run Zephyr On BIO Cores
    Create Platform             ${BIO}

    Wait For Line On Uart       BIO core 0: Hello from dabao/bao1x/bio0
    Wait For Line On Uart       BIO core 3: Hello from dabao/bao1x/bio3

Should Pass Zephyr AES Tests
    Create Platform             ${CRYPTO_AES}

    Wait For Line On Uart       PROJECT EXECUTION SUCCESSFUL

Should Pass Zephyr SPI Loopback Tests
    Create Platform             ${SPI_LOOPBACK}  loopback: SPI.SPILoopback @ spi2 0

    Wait For Line On Uart       PROJECT EXECUTION SUCCESSFUL

Should Pass Zephyr Counter Tests
    Create Platform             ${COUNTER}

    Wait For Line On Uart       PROJECT EXECUTION SUCCESSFUL  timeout=60

Should Pass Zephyr GPIO Tests
    # A wire from PB2 to PB3: the level of the pad, and whether it is driven
    Create Platform             ${GPIO}  iox: { 18 -> iox@19; 178 -> iox@179 }

    Wait For Line On Uart       SUITE PASS - 100.00% [gpio_port_cb_vari]  timeout=60

Should Pass Zephyr ECDSA And ECDH Tests
    # The PSA driver of the public key engine does the operations on the curve
    Create Platform             ${SECP256R1}

    Wait For Line On Uart       PROJECT EXECUTION SUCCESSFUL

Should Echo Over USB
    ${console}=                 Create Platform  ${USB_CDC_ACM}  usb_uart: USB.USB_UART @ sysbus
    Execute Command             usb_uart Register usb 0
    ${serial}=                  Create Terminal Tester  sysbus.usb_uart  endLineOption=TreatCarriageReturnAsEndLine  defaultWaitForEcho=false

    Wait For Line On Uart       DTR set  timeout=30  testerId=${console}
    Write Line To Uart          Hello Dabao over USB  testerId=${serial}
    Wait For Line On Uart       Hello Dabao over USB  testerId=${serial}
