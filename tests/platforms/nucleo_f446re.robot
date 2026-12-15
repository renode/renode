*** Keywords ***
Create Board
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescription @platforms/boards/nucleo_f446re.repl
    Execute Command                 sysbus.cpu IsHalted true

Check PC13
    [Arguments]                     ${expected}
    ${idr}=  Execute Command        sysbus ReadDoubleWord 0x40020810
    Should Be True                  ((int($idr, 0) >> 13) & 1) == ${expected}

*** Test Cases ***
Should Drive LD2 From PA5
    Create Board
    Create LED Tester               sysbus.gpioPortA.ld2
    # Configure PA5 as output and set/reset it through GPIOA_BSRR.
    Execute Command                 sysbus WriteDoubleWord 0x40020000 0xA8000400
    Execute Command                 sysbus WriteDoubleWord 0x40020018 0x20
    Assert LED State                true
    Execute Command                 sysbus WriteDoubleWord 0x40020018 0x200000
    Assert LED State                false

Should Read Active Low B1 On PC13
    Create Board
    Check PC13                      1
    Execute Command                 sysbus.gpioPortC.b1 Press
    Execute Command                 emulation RunFor "0.001"
    Check PC13                      0
    Execute Command                 sysbus.gpioPortC.b1 Release
    Execute Command                 emulation RunFor "0.001"
    Check PC13                      1

Should Raise IRQ38 On USART2 Reception
    Create Board
    # Enable USART2, receiver and RXNE interrupt. IRQ38 is bit 6 in NVIC_ISPR1.
    Execute Command                 sysbus WriteDoubleWord 0x4000440C 0x2024
    ${pending}=  Execute Command    sysbus ReadDoubleWord 0xE000E204
    Should Not Be True              int($pending, 0) & 0x40
    Execute Command                 sysbus.usart2 WriteChar 0x31
    Execute Command                 emulation RunFor "0.001"
    ${pending}=  Execute Command    sysbus ReadDoubleWord 0xE000E204
    Should Be True                  int($pending, 0) & 0x40
    ${data}=  Execute Command       sysbus ReadDoubleWord 0x40004404
    Should Be Equal As Integers     ${data}  0x31
