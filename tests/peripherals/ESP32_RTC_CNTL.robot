*** Variables ***
${XTAL_FREQUENCY}                   40000000

# Registers of the RTC controller of the ESP32 (ESP-IDF components/soc/esp32/register/soc/rtc_cntl_reg.h)
${OPTIONS0}                         0x00
${TIME_UPDATE}                      0x0C
${TIME0}                            0x10
${TIME1}                            0x14
${RESET_STATE}                      0x34
${CLK_CONF}                         0x70
${DATE}                             0x13C
@{STORE}                            0x4C  0x50  0x54  0x58  0xB0  0xB4  0xB8  0xBC
# RESET_STATE of the ESP32-S2 and ESP32-S3, whose map diverges from the ESP32's at 0x30
${RESET_STATE_S2_S3}                0x38

# Fields of OPTIONS0
${SW_SYS_RST}                       0x80000000
${SW_PROCPU_RST}                    0x20
${SW_APPCPU_RST}                    0x10
# Fields of TIME_UPDATE
${UPDATE}                           0x80000000
${TIME_VALID}                       0x40000000
# Fields of RESET_STATE
${APPCPU_STAT_VECTOR_SEL}           0x1000
${PROCPU_STAT_VECTOR_SEL}           0x2000
# ANA_CLK_RTC_SEL of CLK_CONF and its slow clocks
${ANA_CLK_RTC_SEL_SHIFT}            30
${CLK_RC_SLOW}                      0
${CLK_XTAL32K}                      1
${CLK_8MD256}                       2
${CLK_CONF_RESET_VALUE}             0x2210

# Reset causes of RESET_STATE (ESP-IDF components/esp_rom/include/esp32/rom/rtc.h)
${POWERON_RESET}                    1
${SW_RESET}                         3
${SW_CPU_RESET}                     12

# Registers and fields of the RTC calibration of a timer group (ESP-IDF
# components/soc/<chip>/register/soc/timer_group_reg.h)
${RTCCALICFG}                       0x68
${RTCCALICFG1}                      0x6C
${CALI_START}                       0x80000000
${CALI_RDY}                         0x8000
${CALI_CLK_SEL_SHIFT}               13
${CALI_MAX_SHIFT}                   16
${CALI_VALUE_SHIFT}                 7
${CALI_RC_SLOW}                     0
${CALI_8MD256}                      1

*** Keywords ***
Create Machine
    [Arguments]                     ${generation}=ESP32  ${rtc_cntl}=0x3FF48000  ${timg0}=0x3FF5F000
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString "rtcCntl: Miscellaneous.ESP32_RTC_CNTL @ sysbus ${rtc_cntl} { generation: ESP32Generation.${generation} }; timg0: Timers.ESP32_TIMG @ sysbus ${timg0} { generation: ESP32Generation.${generation} }"
    Execute Command                 emulation SetGlobalAdvanceImmediately True

Write Register
    [Arguments]                     ${offset}  ${value}  ${peripheral}=rtcCntl
    Execute Command                 ${peripheral} WriteDoubleWord ${offset} ${value}

Read Register
    [Arguments]                     ${offset}  ${peripheral}=rtcCntl
    ${value}=  Execute Command      ${peripheral} ReadDoubleWord ${offset}
    ${value}=  Convert To Integer   ${value}
    RETURN                          ${value}

Register Should Be Equal
    [Arguments]                     ${offset}  ${expected}  ${peripheral}=rtcCntl
    ${value}=  Execute Command      ${peripheral} ReadDoubleWord ${offset}
    Should Be Equal As Integers     ${value}  ${expected}

Fill STORE Registers
    FOR  ${i}  ${register}  IN ENUMERATE  @{STORE}
        Write Register              ${register}  ${{ 0x5A5A0000 + ${i} }}
    END

STORE Registers Should Hold What Was Written
    FOR  ${i}  ${register}  IN ENUMERATE  @{STORE}
        Register Should Be Equal    ${register}  ${{ 0x5A5A0000 + ${i} }}
    END

STORE Registers Should Be Clear
    FOR  ${register}  IN  @{STORE}
        Register Should Be Equal    ${register}  0
    END

Reset Causes Should Be
    [Arguments]                     ${procpu}  ${appcpu}
    ${state}=  Read Register        ${RESET_STATE}
    Should Be Equal As Integers     ${{ ${state} & 0x3F }}  ${procpu}
    Should Be Equal As Integers     ${{ (${state} >> 6) & 0x3F }}  ${appcpu}

STAT_VECTOR_SEL Should Be
    [Arguments]                     ${expected}
    ${state}=  Read Register        ${RESET_STATE}
    Should Be Equal As Integers     ${{ ${state} & (${APPCPU_STAT_VECTOR_SEL} | ${PROCPU_STAT_VECTOR_SEL}) }}  ${expected}

Software Reset
    [Arguments]                     ${bit}
    Write Register                  ${OPTIONS0}  ${bit}
    # SW_SYS_RST resets the machine at the next synchronization
    Execute Command                 emulation RunFor "0.0001"

Read RTC Timer
    # As ESP-IDF's rtc_cntl_ll_get_rtc_time() does on the ESP32: UPDATE, TIME_VALID, then TIME0 and TIME1
    Write Register                  ${TIME_UPDATE}  ${UPDATE}
    ${status}=  Read Register       ${TIME_UPDATE}
    Should Be True                  ${status} & ${TIME_VALID}
    ${low}=  Read Register          ${TIME0}
    ${high}=  Read Register         ${TIME1}
    RETURN                          ${{ ${low} | (${high} << 32) }}

RTC Timer Should Count
    [Arguments]                     ${ticks}  ${seconds}=0.01
    ${start}=  Read RTC Timer
    Execute Command                 emulation RunFor "${seconds}"
    ${count}=  Read RTC Timer
    Should Be Equal As Integers     ${{ ${count} - ${start} }}  ${ticks}

Select Slow Clock
    [Arguments]                     ${clock}
    ${config}=  Read Register       ${CLK_CONF}
    Write Register                  ${CLK_CONF}  ${{ (${config} & ~(3 << ${ANA_CLK_RTC_SEL_SHIFT})) | (${clock} << ${ANA_CLK_RTC_SEL_SHIFT}) }}

Calibrate
    [Arguments]                     ${clock}  ${cycles}
    # As ESP-IDF's rtc_clk_cal_internal() does: CLK_SEL and MAX, START, then RDY and VALUE
    ${config}=  Evaluate            (${clock} << ${CALI_CLK_SEL_SHIFT}) | (${cycles} << ${CALI_MAX_SHIFT})
    Write Register                  ${RTCCALICFG}  ${config}  timg0
    Write Register                  ${RTCCALICFG}  ${{ ${config} | ${CALI_START} }}  timg0
    ${status}=  Read Register       ${RTCCALICFG}  timg0
    Should Be True                  ${status} & ${CALI_RDY}
    ${value}=  Read Register        ${RTCCALICFG1}  timg0
    RETURN                          ${{ ${value} >> ${CALI_VALUE_SHIFT} }}

*** Test Cases ***
Should Have ESP32 Registers At Their Own Offsets
    Create Machine
    # POWERON_RESET for both CPUs and both STAT_VECTOR_SEL bits set; at 0x34 the ESP32-S2 and ESP32-S3 have ANA_CONF
    Register Should Be Equal        ${RESET_STATE}  ${{ ${POWERON_RESET} | (${POWERON_RESET} << 6) | ${APPCPU_STAT_VECTOR_SEL} | ${PROCPU_STAT_VECTOR_SEL} }}
    Register Should Be Equal        ${DATE}  0x1604280
    Fill STORE Registers
    STORE Registers Should Hold What Was Written

Should Report Reset Causes Of Both CPUs
    Create Machine
    Reset Causes Should Be          ${POWERON_RESET}  ${POWERON_RESET}
    Software Reset                  ${SW_APPCPU_RST}
    Reset Causes Should Be          ${POWERON_RESET}  ${SW_CPU_RESET}
    Software Reset                  ${SW_PROCPU_RST}
    Reset Causes Should Be          ${SW_CPU_RESET}  ${SW_CPU_RESET}
    Software Reset                  ${SW_SYS_RST}
    Reset Causes Should Be          ${SW_RESET}  ${SW_RESET}
    Software Reset                  ${SW_PROCPU_RST}
    Reset Causes Should Be          ${SW_CPU_RESET}  ${SW_RESET}

SW_SYS_RST Should Reset The Machine But Keep STORE
    Create Machine
    ${calibration_config}=  Read Register  ${RTCCALICFG}  timg0
    Write Register                  ${RTCCALICFG}  ${{ 1000 << ${CALI_MAX_SHIFT} }}  timg0
    Fill STORE Registers
    Write Register                  ${RESET_STATE}  ${APPCPU_STAT_VECTOR_SEL}
    Software Reset                  ${SW_SYS_RST}

    # The timer group was reset, the RTC domain was not
    Register Should Be Equal        ${RTCCALICFG}  ${calibration_config}  timg0
    STORE Registers Should Hold What Was Written
    STAT_VECTOR_SEL Should Be       ${APPCPU_STAT_VECTOR_SEL}

SW_PROCPU_RST Should Pulse ProCpuReset
    Create Machine
    Execute Command                 machine LoadPlatformDescriptionFromString "procpuReset: Miscellaneous.LED @ sysbus; rtcCntl: { ProCpuReset -> procpuReset@0 }"
    Create Log Tester               0
    Execute Command                 logLevel -1 procpuReset

    # Neither of the other software resets restarts the PRO CPU alone
    Software Reset                  ${SW_APPCPU_RST}
    Software Reset                  ${SW_SYS_RST}
    Should Not Be In Log            procpuReset: LED state changed

    Software Reset                  ${SW_PROCPU_RST}
    Wait For Log Entry              procpuReset: LED state changed to True
    Wait For Log Entry              procpuReset: LED state changed to False

Machine Reset Should Restore The Power-On State
    Create Machine
    Fill STORE Registers
    Write Register                  ${RESET_STATE}  0
    Software Reset                  ${SW_PROCPU_RST}
    Select Slow Clock               ${CLK_XTAL32K}
    Execute Command                 machine Reset

    STORE Registers Should Be Clear
    Reset Causes Should Be          ${POWERON_RESET}  ${POWERON_RESET}
    STAT_VECTOR_SEL Should Be       ${{ ${APPCPU_STAT_VECTOR_SEL} | ${PROCPU_STAT_VECTOR_SEL} }}
    Register Should Be Equal        ${CLK_CONF}  ${CLK_CONF_RESET_VALUE}
    # RC_SLOW again
    RTC Timer Should Count          1500

RTC Timer Should Count RC_SLOW At 150 kHz
    Create Machine
    RTC Timer Should Count          1500

RTC Timer Should Go On From Its Count Over A Clock Switch
    Create Machine
    ${start}=  Read RTC Timer
    Execute Command                 emulation RunFor "0.01"
    Select Slow Clock               ${CLK_XTAL32K}
    ${count}=  Read RTC Timer
    Should Be Equal As Integers     ${{ ${count} - ${start} }}  1500
    # The 32 kHz crystal, 327.68 ticks in 10 ms
    RTC Timer Should Count          327
    Select Slow Clock               ${CLK_8MD256}
    # RC_FAST / 256, 332.03 ticks in 10 ms
    RTC Timer Should Count          332
    Select Slow Clock               ${CLK_RC_SLOW}
    RTC Timer Should Count          1500

ESP32-S2 Should Count Its RTC Timer And Calibrate At Its Own Clocks
    Create Machine                  ESP32S2  0x3F408000  0x3F41F000
    # RC_SLOW of the ESP32-S2 is 90 kHz (ESP-IDF components/soc/esp32s2/include/soc/clk_tree_defs.h)
    RTC Timer Should Count          900
    ${value}=  Calibrate            ${CALI_RC_SLOW}  1000
    Should Be Equal As Integers     ${value}  ${{ 1000 * ${XTAL_FREQUENCY} // 90000 }}
    # RC_FAST of the ESP32-S2 is 8.5 MHz, divided by 256
    ${value}=  Calibrate            ${CALI_8MD256}  20000
    Should Be Equal As Integers     ${value}  ${{ 20000 * ${XTAL_FREQUENCY} * 256 // 8500000 }}

ESP32-S3 Should Keep Its Register Map And Clocks
    Create Machine                  ESP32S3  0x60008000  0x6001F000
    ${state}=  Read Register        ${RESET_STATE_S2_S3}
    Should Be Equal As Integers     ${{ ${state} & 0xFFF }}  ${{ ${POWERON_RESET} | (${POWERON_RESET} << 6) }}
    # RC_SLOW of the ESP32-S3 is 136 kHz
    RTC Timer Should Count          1360
    ${value}=  Calibrate            ${CALI_RC_SLOW}  1000
    Should Be Equal As Integers     ${value}  ${{ 1000 * ${XTAL_FREQUENCY} // 136000 }}
    ${value}=  Calibrate            ${CALI_8MD256}  1000
    Should Be Equal As Integers     ${value}  ${{ 1000 * ${XTAL_FREQUENCY} // 68359 }}
