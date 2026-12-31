*** Settings ***
Documentation     LED PWM controller with the ESP-IDF examples ledc_basic and ledc_fade (hardware fades, fade end interrupt).
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Variables ***
${LEDC}           sysbus.ledc

*** Keywords ***
Start
    [Arguments]    ${example}
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/${example}.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True

Value Of
    [Arguments]    ${command}
    ${v}=    Execute Command    ${LEDC} ${command}
    ${v}=    Evaluate    float($v.strip())
    RETURN    ${v}

*** Test Cases ***
Should Output 4 kHz At 50 Percent
    Start    ledc_basic
    Wait For Line On Uart    main_task: Returned from app_main()    timeout=2
    ${f}=    Value Of    Frequency 0
    Should Be True    abs(${f} - 4000) < 40    frequency ${f} Hz
    ${d}=    Value Of    Duty 0
    Should Be True    abs(${d} - 0.5) < 0.001    duty ${d}

Should Fade Up And Down
    [Documentation]    ledc_set_fade_with_time(4000, 3000 ms) at 3993 Hz: the driver computes 11979 cycles / 4000 steps
    ...                = 2 cycles per step (integer division), so the hardware fade lasts about 2 s, in 1023-step chunks
    ...                chained by the fade end interrupt.
    Start    ledc_fade
    Wait For Line On Uart    1. LEDC fade up to duty = 4000    timeout=2
    Execute Command    emulation RunFor "1.0"
    ${mid}=    Value Of    DutyValue 2
    Should Be True    1800 < ${mid} < 2200    duty after 1 s: ${mid}
    Wait For Line On Uart    2. LEDC fade down to duty = 0    timeout=1.2
    ${top}=    Value Of    DutyValue 2
    Should Be True    abs(${top} - 4000) < 5    duty at the end of the fade: ${top}
    Should Not Be On Uart    3. LEDC set duty    timeout=1.9
    Wait For Line On Uart    3. LEDC set duty = 4000 without fade    timeout=0.3
    ${low}=    Value Of    DutyValue 2
    Should Be True    ${low} < 5    duty after fading down: ${low}
    Wait For Line On Uart    4. LEDC set duty = 0 without fade    timeout=1.2
