*** Settings ***
Documentation     RMT transmit and WS2812 LEDs: ESP-IDF blink on the DevKitC-1 RGB LED, and rmt/led_strip (24 LEDs,
...               more than one RMT memory block: ping-pong refill on TX threshold interrupts).
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Keywords ***
Start
    [Arguments]    ${script}
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/${script}.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True

Color
    [Arguments]    ${led}
    ${c}=    Execute Command    ${led}
    ${c}=    Evaluate    $c.strip()
    RETURN    ${c}

*** Test Cases ***
Should Blink The DevKitC-1 RGB LED
    [Documentation]    blink with CONFIG_BLINK_LED_STRIP: white (16, 16, 16) for 500 ms, then off.
    Start    devkitc1_blink
    Wait For Line On Uart    Turning the LED ON!    timeout=2
    Execute Command    emulation RunFor "0.01"
    ${on}=    Color    sysbus.rmt.rgb_led Color 0
    Should Be Equal    ${on}    \#101010
    Wait For Line On Uart    Turning the LED OFF!    timeout=0.6
    Execute Command    emulation RunFor "0.01"
    ${off}=    Color    sysbus.rmt.rgb_led Color 0
    Should Be Equal    ${off}    \#000000

Should Drive 24 LEDs
    [Documentation]    The example lights every third LED with a rainbow, shows it, then clears the strip and moves on
    ...                (one lit frame, one dark frame). Sampled 10 times, 3 ms apart: some sample shows 8 lit LEDs.
    Start    rmt_led_strip
    Wait For Line On Uart    Start LED rainbow chase    timeout=2
    ${best}=    Set Variable    0
    FOR    ${i}    IN RANGE    10
        Execute Command    emulation RunFor "0.003"
        ${colors}=    Color    sysbus.rmt.strip Colors
        ${n}=    Evaluate    len($colors.split())
        Should Be Equal As Integers    ${n}    24
        ${lit}=    Evaluate    sum(1 for c in $colors.split() if c != "#000000")
        ${best}=    Evaluate    max(${best}, ${lit})
    END
    Should Be Equal As Integers    ${best}    8
    ${frames}=    Execute Command    sysbus.rmt.strip Frames
    Should Be True    int($frames.strip(), 0) >= 2    frames: ${frames}
