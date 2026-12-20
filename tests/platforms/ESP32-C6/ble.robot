*** Settings ***
Documentation     BLE with the ESP-IDF example bluetooth/nimble/bleprph. The NimBLE host runs unmodified;
...               the closed radio controller is replaced at the HCI boundary (peripherals/ESP32C6_BleController.cs),
...               which also plays a simulated central (the "phone").
Library           String
Test Setup        Start
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      180 seconds

*** Variables ***
${BLE}            sysbus.ble
${SERVICE}        59462F12-9543-9999-12C8-58B459A2712D
${CHR}            33333333-2222-2222-1111-111100000000

*** Keywords ***
Start
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/bleprph.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Create Log Tester    5    defaultPauseEmulation=True
    Wait For Log Entry    advertising on    timeout=4

Connect And Discover
    Execute Command    ${BLE} Connect
    Wait For Line On Uart    connection established; status=0    timeout=2
    Execute Command    ${BLE} Discover
    Wait For Log Entry    discovery done    timeout=3

Value
    [Arguments]    ${property}
    ${v}=    Execute Command    ${BLE} ${property}
    ${v}=    Strip String    ${v}
    RETURN    ${v}

*** Test Cases ***
Should Advertise Name
    ${name}=    Value    AdvertisedName
    # extended advertising data of the example (main.c ext_adv_pattern_1)
    Should Be Equal    ${name}    nimble-bleprph-e
    ${adv}=    Value    Advertising
    Should Be Equal    ${adv}    True

Should Discover Custom Service
    Connect And Discover
    ${c}=    Value    Characteristics
    # read 0x02 | write 0x08 | notify 0x10 | indicate 0x20
    Should Contain    ${c}    ${CHR}:0x3A
    Should Match Regexp    ${c}    ${CHR}:0x3A:cccd[=]0x[0-9A-F]{4}

Should Write And Read Back
    Connect And Discover
    Execute Command    ${BLE} Write "${CHR}" "A"
    Wait For Log Entry    write ${CHR} = "A" accepted    timeout=2
    Execute Command    ${BLE} Read "${CHR}"
    Wait For Log Entry    read ${CHR}    timeout=2
    ${v}=    Value    LastReadUnsigned
    Should Be Equal As Integers    ${v}    65

Should Subscribe
    Connect And Discover
    Execute Command    ${BLE} Subscribe "${CHR}"
    Wait For Line On Uart    subscribe event; conn_handle=\\d+ attr_handle=\\d+ reason=1 prevn=0 curn=1    timeout=2    treatAsRegex=true

Should Reconnect After Disconnect
    [Documentation]    bleprph restarts advertising as soon as a central connects (several links allowed),
    ...                so the central can connect again right after disconnecting.
    Connect And Discover
    Execute Command    ${BLE} Disconnect
    Wait For Line On Uart    disconnect;    timeout=2
    ${c}=    Value    Connected
    Should Be Equal    ${c}    False
    ${adv}=    Value    Advertising
    Should Be Equal    ${adv}    True
    Execute Command    ${BLE} Connect
    Wait For Line On Uart    connection established; status=0    timeout=2

Should Keep Link After Save And Load
    [Documentation]    Saved while the link is idle: after loading, the central still talks to the firmware.
    Connect And Discover
    Execute Command    ${BLE} Write "${CHR}" "B"
    Wait For Log Entry    write ${CHR} = "B" accepted    timeout=2
    Execute Command    Save @${TEMPDIR}/bleprph.save
    Execute Command    Clear
    Execute Command    Load @${TEMPDIR}/bleprph.save
    Execute Command    mach set 0
    Create Log Tester    5    defaultPauseEmulation=True
    Execute Command    ${BLE} Read "${CHR}"
    Wait For Log Entry    read ${CHR}    timeout=2
    ${v}=    Value    LastReadUnsigned
    Should Be Equal As Integers    ${v}    66
