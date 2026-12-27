*** Variables ***
${XTAL_FREQUENCY}                   40000000

# Registers of a timer group of the ESP32 (ESP-IDF components/soc/esp32/register/soc/timer_group_reg.h)
${T0LO}                             0x04
${T0UPDATE}                         0x0C
${T1CONFIG}                         0x24
${T1LO}                             0x28
${T1HI}                             0x2C
${T1UPDATE}                         0x30
${T1LOADLO}                         0x3C
${T1LOADHI}                         0x40
${T1LOAD}                           0x44
${WDTCONFIG1}                       0x4C
${WDTFEED}                          0x60
${WDTWPROTECT}                      0x64
${RTCCALICFG}                       0x68
${RTCCALICFG1}                      0x6C
${LACTCONFIG}                       0x70
${LACTLO}                           0x78
${LACTUPDATE}                       0x80
${LACTALARMLO}                      0x84
${LACTALARMHI}                      0x88
${LACTLOADLO}                       0x8C
${LACTLOADHI}                       0x90
${LACTLOAD}                         0x94
${INT_ENA}                          0x98
${INT_RAW}                          0x9C
${INT_ST}                           0xA0
${INT_CLR}                          0xA4

# Fields of T0CONFIG, T1CONFIG and LACTCONFIG
${EN}                               0x80000000
${INCREASE}                         0x40000000
${AUTORELOAD}                       0x20000000
${DIVIDER_SHIFT}                    13
${EDGE_INT_EN}                      0x1000
${LEVEL_INT_EN}                     0x800
${ALARM_EN}                         0x400
# The bit of LACT in INT_ENA, INT_RAW, INT_ST and INT_CLR
${LACT_INT}                         0x8

${WDT_KEY}                          0x50D83AA1

# Fields of RTCCALICFG and RTCCALICFG1
${CALI_START}                       0x80000000
${CALI_RDY}                         0x8000
${CALI_CLK_SEL_SHIFT}               13
${CALI_MAX_SHIFT}                   16
${CALI_VALUE_SHIFT}                 7
${CALI_RC_SLOW}                     0
${CALI_8MD256}                      1

*** Keywords ***
Create Machine
    [Arguments]                     ${generation}=ESP32
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString "timg0: Timers.ESP32_TIMG @ sysbus 0x3FF5F000 { generation: ESP32Generation.${generation} }"
    Execute Command                 emulation SetGlobalAdvanceImmediately True

Write Register
    [Arguments]                     ${offset}  ${value}
    Execute Command                 timg0 WriteDoubleWord ${offset} ${value}

Read Register
    [Arguments]                     ${offset}
    ${value}=  Execute Command      timg0 ReadDoubleWord ${offset}
    ${value}=  Convert To Integer   ${value}
    RETURN                          ${value}

Register Should Be Equal
    [Arguments]                     ${offset}  ${expected}
    ${value}=  Execute Command      timg0 ReadDoubleWord ${offset}
    Should Be Equal As Integers     ${value}  ${expected}

Set Register Bits
    [Arguments]                     ${offset}  ${bits}
    ${value}=  Read Register        ${offset}
    Write Register                  ${offset}  ${{ ${value} | ${bits} }}

Calibrate
    [Arguments]                     ${clock}  ${cycles}
    # As ESP-IDF's rtc_clk_cal_internal() does: CLK_SEL and MAX, START, then RDY and VALUE
    ${config}=  Evaluate            (${clock} << ${CALI_CLK_SEL_SHIFT}) | (${cycles} << ${CALI_MAX_SHIFT})
    Write Register                  ${RTCCALICFG}  ${config}
    Write Register                  ${RTCCALICFG}  ${{ ${config} | ${CALI_START} }}
    ${status}=  Read Register       ${RTCCALICFG}
    Should Be True                  ${status} & ${CALI_RDY}
    ${value}=  Read Register        ${RTCCALICFG1}
    RETURN                          ${{ ${value} >> ${CALI_VALUE_SHIFT} }}

Start LACT As esp_timer Does
    # As esp_timer_impl_init() sets it up on the ESP32: 2 MHz (APB 80 MHz / 40), counting up from 0, level interrupt
    Write Register                  ${LACTCONFIG}  0
    Write Register                  ${LACTLOADLO}  0
    Write Register                  ${LACTLOADHI}  0
    Write Register                  ${LACTLOAD}  1
    Write Register                  ${INT_CLR}  ${LACT_INT}
    Write Register                  ${LACTCONFIG}  ${{ (40 << ${DIVIDER_SHIFT}) | ${EN} | ${INCREASE} | ${LEVEL_INT_EN} }}
    Write Register                  ${INT_ENA}  ${LACT_INT}

Read LACT
    Write Register                  ${LACTUPDATE}  1
    ${count}=  Read Register        ${LACTLO}
    RETURN                          ${count}

Set LACT Alarm
    [Arguments]                     ${alarm}  ${config_bits}=0
    Write Register                  ${LACTALARMLO}  ${alarm}
    Write Register                  ${LACTALARMHI}  0
    Set Register Bits               ${LACTCONFIG}  ${{ ${ALARM_EN} | ${config_bits} }}

LACT Interrupt Should Be
    [Arguments]                     ${raised}
    ${raw}=  Read Register          ${INT_RAW}
    Should Be Equal As Strings      ${{ bool(${raw} & ${LACT_INT}) }}  ${raised}
    ${status}=  Read Register       ${INT_ST}
    Should Be Equal As Strings      ${{ bool(${status} & ${LACT_INT}) }}  ${raised}
    ${irq}=  Execute Command        timg0 LactIRQ IsSet
    Should Be Equal As Strings      ${irq.strip()}  ${raised}

LACT Alarm Should Pulse The Edge Interrupt
    [Arguments]                     ${with_edge_int_en}  ${with_int_ena}  ${pulse}
    Write Register                  ${INT_CLR}  ${LACT_INT}
    Write Register                  ${INT_ENA}  ${{ ${LACT_INT} if ${with_int_ena} else 0 }}
    ${config}=  Read Register       ${LACTCONFIG}
    ${config}=  Evaluate            (${config} & ~${EDGE_INT_EN}) | (${EDGE_INT_EN} if ${with_edge_int_en} else 0)
    Write Register                  ${LACTCONFIG}  ${config}
    ${count}=  Read LACT
    Set LACT Alarm                  ${{ ${count} + 200 }}
    Execute Command                 emulation RunFor "0.0002"

    ${raw}=  Read Register          ${INT_RAW}
    Should Be True                  ${raw} & ${LACT_INT}
    IF  ${pulse}
        Wait For Log Entry          lactEdge: LED state changed to True
        Wait For Log Entry          lactEdge: LED state changed to False
    ELSE
        Should Not Be In Log        lactEdge: LED state changed
    END

Read Watchdog Feeds
    ${feeds}=  Execute Command      timg0 WatchdogFeeds
    ${feeds}=  Convert To Integer   ${feeds}
    RETURN                          ${feeds}

*** Test Cases ***
Should Calibrate With ESP32 Clocks
    Create Machine
    # ESP-IDF's rtc_clk_xtal_freq_estimate() takes the crystal frequency from this calibration: RC_FAST / 256,
    # RC_FAST being 8.5 MHz on the ESP32
    ${value}=  Calibrate            ${CALI_8MD256}  20000
    Should Be Equal As Integers     ${value}  ${{ 20000 * ${XTAL_FREQUENCY} * 256 // 8500000 }}
    # RC_SLOW is 150 kHz on the ESP32
    ${value}=  Calibrate            ${CALI_RC_SLOW}  1000
    Should Be Equal As Integers     ${value}  ${{ 1000 * ${XTAL_FREQUENCY} // 150000 }}

Should Calibrate ESP32-S3 With Its Own Clocks
    Create Machine                  ESP32S3
    ${value}=  Calibrate            ${CALI_RC_SLOW}  1000
    Should Be Equal As Integers     ${value}  ${{ 1000 * ${XTAL_FREQUENCY} // 136000 }}
    ${value}=  Calibrate            ${CALI_8MD256}  1000
    Should Be Equal As Integers     ${value}  ${{ 1000 * ${XTAL_FREQUENCY} // 68359 }}

LACT Should Count At APB Frequency Over Divider
    Create Machine
    Start LACT As esp_timer Does
    ${start}=  Read LACT
    Execute Command                 emulation RunFor "0.001"
    ${count}=  Read LACT
    Should Be Equal As Integers     ${{ ${count} - ${start} }}  2000

LACT Alarm Should Raise Level Interrupt And Clear ALARM_EN
    Create Machine
    Start LACT As esp_timer Does
    ${count}=  Read LACT
    # 1 ms ahead
    ${alarm}=  Evaluate             ${count} + 2000
    Set LACT Alarm                  ${alarm}

    Execute Command                 emulation RunFor "0.0009"
    LACT Interrupt Should Be        False

    Execute Command                 emulation RunFor "0.0002"
    LACT Interrupt Should Be        True
    ${config}=  Read Register       ${LACTCONFIG}
    Should Be Equal As Integers     ${{ ${config} & ${ALARM_EN} }}  0
    ${count}=  Read LACT
    Should Be True                  ${count} >= ${alarm}

    Write Register                  ${INT_CLR}  ${LACT_INT}
    LACT Interrupt Should Be        False

LACT Alarm Already Passed Should Not Fire
    Create Machine
    Start LACT As esp_timer Does
    Execute Command                 emulation RunFor "0.001"
    ${count}=  Read LACT
    # The count would reach it only after a wrap of the 64-bit counter
    Set LACT Alarm                  ${{ ${count} - 10 }}
    Execute Command                 emulation RunFor "0.001"
    LACT Interrupt Should Be        False

    ${count}=  Read LACT
    Set LACT Alarm                  ${{ ${count} + 200 }}
    Execute Command                 emulation RunFor "0.0002"
    LACT Interrupt Should Be        True

LACT CONFIG Writes That Keep Counting Should Not Slow It
    Create Machine
    Start LACT As esp_timer Does
    # Far ahead
    Write Register                  ${LACTALARMLO}  0
    Write Register                  ${LACTALARMHI}  1
    ${config}=  Read Register       ${LACTCONFIG}
    ${start}=  Read LACT
    # esp_timer writes LACTCONFIG, setting ALARM_EN, on every alarm: 100 such writes 2.6 counts apart
    FOR  ${i}  IN RANGE  100
        Execute Command             emulation RunFor "0.0000013"
        Write Register              ${LACTCONFIG}  ${{ ${config} | (${ALARM_EN} if ${i} % 2 == 0 else 0) }}
    END
    ${count}=  Read LACT
    Should Be Equal As Integers     ${{ ${count} - ${start} }}  260

LACT Alarm With AUTORELOAD Should Continue From LOAD
    Create Machine
    Start LACT As esp_timer Does
    Write Register                  ${LACTLOADLO}  5000000
    Write Register                  ${LACTLOADHI}  0
    ${count}=  Read LACT
    Set LACT Alarm                  ${{ ${count} + 2000 }}  ${AUTORELOAD}
    Execute Command                 emulation RunFor "0.0011"
    LACT Interrupt Should Be        True
    # 0.1 ms on from LOAD
    ${count}=  Read LACT
    Should Be Equal As Integers     ${count}  5000200

LACT Alarm Should Pulse Edge Interrupt Only With EDGE_INT_EN And INT_ENA
    Create Machine
    Execute Command                 machine LoadPlatformDescriptionFromString "lactEdge: Miscellaneous.LED @ sysbus; timg0: { LactEdgeIRQ -> lactEdge@0 }"
    Create Log Tester               0
    Execute Command                 logLevel -1 lactEdge
    Start LACT As esp_timer Does

    LACT Alarm Should Pulse The Edge Interrupt  with_edge_int_en=False  with_int_ena=True  pulse=False
    LACT Alarm Should Pulse The Edge Interrupt  with_edge_int_en=True  with_int_ena=False  pulse=False
    LACT Alarm Should Pulse The Edge Interrupt  with_edge_int_en=True  with_int_ena=True  pulse=True

T1 Should Count Up And Down And Latch At Its Own Registers
    Create Machine
    Write Register                  ${T0UPDATE}  1
    ${t0}=  Read Register           ${T0LO}
    # 1 MHz (APB 80 MHz / 80) from a loaded value
    Write Register                  ${T1CONFIG}  0
    Write Register                  ${T1LOADLO}  1000000
    Write Register                  ${T1LOADHI}  0
    Write Register                  ${T1LOAD}  1
    Write Register                  ${T1CONFIG}  ${{ (80 << ${DIVIDER_SHIFT}) | ${EN} | ${INCREASE} }}
    Write Register                  ${T1UPDATE}  1
    Register Should Be Equal        ${T1LO}  1000000
    Register Should Be Equal        ${T1HI}  0

    Execute Command                 emulation RunFor "0.001"
    # Nothing latched since
    Register Should Be Equal        ${T1LO}  1000000
    Write Register                  ${T1UPDATE}  1
    Register Should Be Equal        ${T1LO}  1001000

    # Down with INCREASE cleared
    Write Register                  ${T1CONFIG}  ${{ (80 << ${DIVIDER_SHIFT}) | ${EN} }}
    Execute Command                 emulation RunFor "0.001"
    Write Register                  ${T1UPDATE}  1
    Register Should Be Equal        ${T1LO}  1000000

    # T0 is left as it was
    Write Register                  ${T0UPDATE}  1
    Register Should Be Equal        ${T0LO}  ${t0}

Watchdog Registers Should Take Writes Only Under The Key
    Create Machine
    ${feeds}=  Read Watchdog Feeds
    Write Register                  ${WDTWPROTECT}  ${WDT_KEY}
    Write Register                  ${WDTFEED}  1
    ${count}=  Read Watchdog Feeds
    Should Be Equal As Integers     ${count}  ${{ ${feeds} + 1 }}
    Write Register                  ${WDTCONFIG1}  0x50000
    Register Should Be Equal        ${WDTCONFIG1}  0x50000

    # Any other value locks them, as ESP-IDF's wdt_hal_write_protect_enable() does with 0
    Write Register                  ${WDTWPROTECT}  0
    Write Register                  ${WDTFEED}  1
    ${count}=  Read Watchdog Feeds
    Should Be Equal As Integers     ${count}  ${{ ${feeds} + 1 }}
    Write Register                  ${WDTCONFIG1}  0x70000
    Register Should Be Equal        ${WDTCONFIG1}  0x50000
