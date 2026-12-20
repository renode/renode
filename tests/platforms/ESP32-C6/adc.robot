*** Settings ***
Documentation     ADC1 oneshot (tests/fw/adc_check): ideal conversion, code = V / full scale * 4095,
...               full scale 1.0 / 1.3 / 1.9 / 3.3 V for 0 / 2.5 / 6 / 12 dB.
Library           String
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Variables ***
${ADC}            sysbus.apb_saradc

*** Keywords ***
Start
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/adc_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True

Raw Of
    [Arguments]    ${pattern}
    ${l}=    Wait For Line On Uart    ${pattern}    timeout=2    treatAsRegex=true
    ${m}=    Get Regexp Matches    ${l.Line}    raw=([0-9]+)    1
    RETURN    ${m}[0]

*** Test Cases ***
Should Scale With Attenuation
    Start
    Execute Command    ${ADC} SetChannelVoltage 0 0.5
    ${r0}=    Raw Of    ADC atten=0
    ${r1}=    Raw Of    ADC atten=1
    ${r2}=    Raw Of    ADC atten=2
    Should Be True    abs(${r0} - 2047) <= 2    0 dB: ${r0}
    Should Be True    abs(${r1} - 1575) <= 2    2.5 dB: ${r1}
    Should Be True    abs(${r2} - 1077) <= 2    6 dB: ${r2}

Should Read Each Channel
    Start
    FOR    ${ch}    IN RANGE    7
        ${v}=    Evaluate    0.4 + 0.4 * ${ch}
        Execute Command    ${ADC} SetChannelVoltage ${ch} ${v}
    END
    Wait For Line On Uart    ADC ready    timeout=3
    FOR    ${ch}    IN RANGE    7
        ${raw}=    Raw Of    ADC ch=${ch} raw
        ${exp}=    Evaluate    int((0.4 + 0.4 * ${ch}) / 3.3 * 4095)
        Should Be True    abs(${raw} - ${exp}) <= 2    channel ${ch}: ${raw}, expected ${exp}
    END
