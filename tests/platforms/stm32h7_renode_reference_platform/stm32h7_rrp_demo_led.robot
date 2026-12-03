*** Settings ***
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+off\\s+: Turn off LED
...                                 \\s+on\\s+: Turn on LED
...                                 \\s+blink\\s+: Blink LED on and off
...                                 \\s+get_info\\s+: Get LED information
...                                 \\s+set_brightness\\s+: Set LED brightness
...                                 \\s+set_color\\s+: Set LED color
...                                 \\s+set_channel\\s+: Set LED channel
...                                 \\s+write_channels\\s+: Write to LED channels

@{LED_INFO}
...                                 \\s+rgbled
...                                 \\s+leds
...                                 \\s+pwmleds

@{LED_INFO_RGBLED}
...                                 rgbled: getting LED 0 information
...                                 Label\\s+: <NULL>
...                                 Index\\s+: 0
...                                 Num colors : 3
...                                 Colors\\s+: red:green:blue

*** Keywords ***
Prepare LED Testers
    ${red}=                         Create LED Tester  sysbus.gpioPortD.redRgbLed  defaultTimeout=5
    ${green}=                       Create LED Tester  sysbus.gpioPortD.greenRgbLed  defaultTimeout=5
    ${blue}=                        Create LED Tester  sysbus.gpioPortD.blueRgbLed  defaultTimeout=5
    RETURN                          ${red}  ${green}  ${blue}

Prepare PWMLED Testers
    ${pwm0}=                        Create LED Tester  sysbus.gpioPortB.pwmled0  defaultTimeout=5
    ${pwm1}=                        Create LED Tester  sysbus.gpioPortC.pwmled1  defaultTimeout=5
    ${pwm2}=                        Create LED Tester  sysbus.gpioPortC.pwmled2  defaultTimeout=5
    RETURN                          ${pwm0}  ${pwm1}  ${pwm2}

Should Be Equal Within Range
    [Arguments]                     ${value0}  ${value1}  ${range}
    ${diff}=                        Evaluate  abs(${value0} - ${value1})
    Should Be True                  ${diff} <= ${range}

Assert LEDs On
    [Arguments]                     ${red_led}  ${green_led}  ${blue_led}
    Assert LED State                true  testerId=${red_led}
    Assert LED State                true  testerId=${green_led}
    Assert LED State                true  testerId=${blue_led}

Assert LEDs Off
    [Arguments]                     ${red_led}  ${green_led}  ${blue_led}
    Assert LED State                false  testerId=${red_led}
    Assert LED State                false  testerId=${green_led}
    Assert LED State                false  testerId=${blue_led}

Switch LEDs
    [Arguments]                     ${type}  ${state}
    Write Line To Uart              led ${state} ${type} 0
    Write Line To Uart              led ${state} ${type} 1
    Write Line To Uart              led ${state} ${type} 2

Switch ${ledType} On And Off And Assert State
    [Arguments]                     ${led1}  ${led2}  ${led3}
    Assert LEDs Off                 ${led1}  ${led2}  ${led3}
    Switch LEDs                     ${ledType}  on
    Assert LEDs On                  ${led1}  ${led2}  ${led3}
    Switch LEDs                     ${ledType}  off
    Assert LEDs Off                 ${led1}  ${led2}  ${led3}

*** Test Cases ***
Should List LED Commands
    Prepare Machine
    Should Respond With             led
    ...                             ${COMMANDS}  treatAsRegex=true
    Provides                        MachineBooted

Should Fail LED ON RGBLEDS
    Requires                        MachineBooted
    Should Respond With             led on rgbled 0
    ...                             Error: -88
    Should Respond With             led on rgbled 1
    ...                             Error: -88
    Should Respond With             led on rgbled 2
    ...                             Error: -88

Should Switch LEDS On And Off
    Requires                        MachineBooted
    ${red}  ${green}  ${blue}=      Prepare LED Testers
    Switch leds On And Off And Assert State
    ...                             ${red}  ${green}  ${blue}

Should Switch PWMLEDS On And Off
    Requires                        MachineBooted
    ${pwm0}  ${pwm1}  ${pwm2}=      Prepare PWMLED Testers
    Switch pwmleds On And Off And Assert State
    ...                             ${pwm0}  ${pwm1}  ${pwm2}

Should Execute LED BLINK
    Requires                        MachineBooted
    Create LED Tester               sysbus.gpioPortB.pwmled0  defaultTimeout=1
    Write Line To Uart              led blink pwmleds 0 500 500
    Assert LED Is Blinking          testDuration=5  onDuration=0.5  offDuration=0.5

Should Execute LED GET_INFO
    Requires                        MachineBooted
    Should Respond With             led get_info
    ...                             ${LED_INFO}  treatAsRegex=true
    Should Respond With             led get_info rgbled 0
    ...                             ${LED_INFO_RGBLED}  treatAsRegex=true

Should Execute LED SET_BRIGHTNESS RGBLED
    Requires                        MachineBooted
    ${red}=                         Create LED Tester  sysbus.gpioPortD.redRgbLed  defaultTimeout=1
    Should Respond With             led set_brightness leds 0 100
    ...                             leds: setting LED 0 brightness to 100
    Assert LED State                true  testerId=${red}
    Should Respond With             led set_brightness leds 0 0
    ...                             leds: setting LED 0 brightness to 0
    Assert LED State                false  testerId=${red}

Should Execute LED SET_BRIGHTNESS PWMLED
    Requires                        MachineBooted
    Create LED Tester               sysbus.gpioPortB.pwmled0  defaultTimeout=1
    Should Respond With             led set_brightness pwmleds 0 10
    ...                             pwmleds: setting LED 0 brightness to 10
    Execute Command                 emulation RunFor "1"
    ${hp}=                          Execute Command  gpioPortB.pwmled0 HighPercentage
    ${hpn}=                         Convert To Number  ${hp}
    Should Be Equal Within Range    10  ${hpn}  0.60

Should Execute LED SET_COLOR
    Requires                        MachineBooted
    ${red}  ${green}  ${blue}=      Prepare LED Testers
    Should Respond With             led set_color rgbled 0 255 255 255
    ...                             rgbled: setting LED 0 color to 255:255:255
    Assert LEDs On                  ${red}  ${green}  ${blue}
    Should Respond With             led set_color rgbled 0 0 0 0
    ...                             rgbled: setting LED 0 color to 0:0:0
    Assert LEDs Off                 ${red}  ${green}  ${blue}
