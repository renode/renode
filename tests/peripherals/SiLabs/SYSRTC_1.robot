*** Variables ***
${SYSRTC}                       ${0x500A8000}
${SYSRTC_ENABLE}                       ${SYSRTC+0x04}
${SYSRTC_COMMAND}                      ${SYSRTC+0x10}
${SYSRTC_COUNTER}                      ${SYSRTC+0x18}
${GROUP0_IF}                    ${SYSRTC+0x40}
${GROUP0_CTRL}                  ${SYSRTC+0x48}
${GROUP0_CMP0}                  ${SYSRTC+0x4C}
${COMP0IF}                      0x2

*** Keywords ***
Create Running SYSRTC
    Execute Command             mach create
    Execute Command             machine LoadPlatformDescription @platforms/boards/silabs/brd4186c.repl
    Execute Command             cpu IsHalted true
    Execute Command             sysbus WriteDoubleWord ${SYSRTC_ENABLE} 1
    Execute Command             sysbus WriteDoubleWord ${GROUP0_CTRL} 1
    Execute Command             sysbus WriteDoubleWord ${SYSRTC_COMMAND} 1
    Execute Command             emulation RunFor "0.1"

Read Value
    [Arguments]                 ${address}
    ${value}=                   Execute Command  sysbus ReadDoubleWord ${address}
    RETURN                      ${{ int($value, 16) }}

Compare Flag Should Be
    [Arguments]                 ${expected}
    ${flags}=                   Read Value  ${GROUP0_IF}
    Should Be True              (${flags} & ${COMP0IF}) == ${expected}

*** Test Cases ***
Should Match A Compare Value The Counter Has Just Passed Only Once
    Create Running SYSRTC
    # The reset compare value of zero has already matched.
    Execute Command             sysbus WriteDoubleWord ${GROUP0_IF} 0
    Compare Flag Should Be      0

    ${counter}=                 Read Value  ${SYSRTC_COUNTER}
    Execute Command             sysbus WriteDoubleWord ${GROUP0_CMP0} ${{ ${counter} - 1 }}
    Compare Flag Should Be      ${COMP0IF}

    Execute Command             sysbus WriteDoubleWord ${GROUP0_IF} 0
    Execute Command             emulation RunFor "0.1"

    Compare Flag Should Be      0
    ${later}=                   Read Value  ${SYSRTC_COUNTER}
    Should Be True              ${later} > ${counter} + 1000

Should Match A Future Compare Value
    Create Running SYSRTC
    ${counter}=                 Read Value  ${SYSRTC_COUNTER}
    Execute Command             sysbus WriteDoubleWord ${GROUP0_CMP0} ${{ ${counter} + 100 }}
    # The reset compare value of zero has already matched.
    Execute Command             sysbus WriteDoubleWord ${GROUP0_IF} 0
    Compare Flag Should Be      0

    Execute Command             emulation RunFor "0.1"

    Compare Flag Should Be      ${COMP0IF}
