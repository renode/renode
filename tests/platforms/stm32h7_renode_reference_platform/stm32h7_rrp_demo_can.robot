*** Settings ***
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+start\\s+: Start CAN controller
...                                 \\s+stop\\s+: Stop CAN controller
...                                 \\s+show\\s+: Show CAN controller information
...                                 \\s+bitrate\\s+: Set CAN controller bitrate (sample point and SJW optional)
...                                 \\s+timing\\s+: Set CAN controller timing
...                                 \\s+mode\\s+: Set CAN controller mode
...                                 \\s+send\\s+: Enqueue a CAN frame for sending
...                                 \\s+filter\\s+: CAN rx filter commands
...                                 \\s+dump\\s+: Dump all CAN controller RX frames

@{CAN_SHOW}
...                                 core clock:\\s+80000000 Hz
...                                 max bitrate:\\s+1000000 bps
...                                 max std filters: 28
...                                 max ext filters: 8
...                                 capabilities:\\s+normal loopback listen-only
...                                 mode:\\s+normal
...                                 state:\\s+stopped
...                                 rx errors:\\s+0
...                                 tx errors:\\s+0
...                                 timing:\\s+sjw 1..128, prop_seg 0..0, phase_seg1 2..256, phase_seg2 2..128, prescaler 1..512
...                                 transceiver:\\s+can-phy2
...                                 statistics:
...                                 \\s+bit errors:\\s+0
...                                 \\s+bit0 errors:\\s+0
...                                 \\s+bit1 errors:\\s+0
...                                 \\s+stuff errors:\\s+0
...                                 \\s+crc errors:\\s+0
...                                 \\s+form errors:\\s+0
...                                 \\s+ack errors:\\s+0
...                                 \\s+rx overruns:\\s+0

@{LOOPBACK}
...                                 enqueuing CAN frame #0 with standard (11-bit) CAN ID 0x050, RTR 0, CAN FD 0, BRS 0, DLC 1
...                                 CAN frame #0 successfully sent
...                                 can@4000a000.*050.*\\[1\\].*01

*** Keywords ***
Start CAN
    [Arguments]                     ${testerId1}  ${testerId2}
    Write Line To Uart              can start can@4000a000  testerId=${testerId1}
    Write Line To Uart              can start can@4000a000  testerId=${testerId2}

Add Filter
    [Arguments]                     ${testerId}  ${canId}
    ${testerId} Should Respond With
    ...                             can filter add can@4000a000 0x0${canId} 0xf0
    ...                             adding filter with standard (11-bit) CAN ID 0x0${canId}, CAN ID mask 0x0f0

Check CAN State
    [Arguments]                     ${state}
    Should Respond With             can show can@4000a000
    ...                             state:\\s+${state}  treatAsRegex=true

Send Frame
    [Arguments]                     ${testerId}  ${canId}  ${number}
    ${testerId} Should Respond With
    ...                             can send can@4000a000 0x${canId} 0x0${number}
    ...                             enqueuing CAN frame #\\d .* CAN ID 0x0${canId}.*  treatAsRegex=true
    Wait For Line On Uart           CAN frame #\\d successfully sent  testerId=${testerId}  treatAsRegex=true

Send And Receive Frame
    [Arguments]                     ${testerId1}  ${testerId2}  ${canId}  ${number}
    Write Line To Uart              can send can@4000a000 0x${canId} 0x0${number}  testerId=${testerId1}
    Wait For Line On Uart           can@4000a000.*0${canId}.*1.*0${number}  testerId=${testerId2}  treatAsRegex=true

*** Test Cases ***
Should List CAN Commands
    Prepare Machine
    Should Respond With             can
    ...                             ${COMMANDS}  treatAsRegex=true
    Provides                        MachineBooted

Should Execute CAN SHOW
    Requires                        MachineBooted
    Should Respond With             can show can@4000a000
    ...                             ${CAN_SHOW}  treatAsRegex=true

Should START And STOP
    Requires                        MachineBooted

    Check CAN State                 stopped
    Write Line To Uart              can start can@4000a000

    Check CAN State                 error-active
    Write Line To Uart              can stop can@4000a000

    Should Not Be On Uart           failed to stop CAN controller (err -120)
    Check CAN State                 stopped

Should Fail To Enqueue Frame When CAN Is Not Started
    Requires                        MachineBooted
    Should Respond With             can send can@4000a000 0x123 aa bb cc
    ...                             failed to enqueue CAN frame #0 (err -115)

Should Enqueue Frame When CAN Is Started
    Requires                        MachineBooted
    Write Line To Uart              can start can@4000a000
    Should Respond With             can send can@4000a000 0x123 aa bb cc
    ...                             enqueuing CAN frame #0 with standard (11-bit) CAN ID 0x123, RTR 0, CAN FD 0, BRS 0, DLC 3

Should Send Message In Loopback Mode
    Requires                        MachineBooted

    Write Line To Uart              can mode can@4000a000 loopback
    Write Line To Uart              can filter add can@4000a000 0x50 0xf0
    Write Line To Uart              can start can@4000a000

    Should Respond With             can send can@4000a000 0x50 0x01
    ...                             ${LOOPBACK}  treatAsRegex=true

Should Verify Bitrate
    ${tester1}  ${tester2}=         Prepare Two Machines
    Start CAN                       ${tester1}  ${tester2}

    ${tester1} Should Respond With  can bitrate can@4000a000 500000
    ...                             setting bitrate to 500000 bps

    Write Line To Uart              can filter add can@4000a000 0x60 0xf0  testerId=${tester1}
    Send And Receive Frame          ${tester2}  ${tester1}  60  1

Should Verify Dumping Received Messages
    ${tester1}  ${tester2}=         Prepare Two Machines
    Start CAN                       ${tester1}  ${tester2}

    ${tester2} Should Respond With  can dump can@4000a000
    ...                             dumping CAN RX frames on device can@4000a000

    Send And Receive Frame          ${tester1}  ${tester2}  60  1
    Send And Receive Frame          ${tester1}  ${tester2}  61  2

Should Verify Message Filtering
    ${tester1}  ${tester2}=         Prepare Two Machines

    Add Filter                      ${tester1}  50
    Add Filter                      ${tester2}  60

    Start CAN                       ${tester1}  ${tester2}

    Send Frame                      ${tester1}  61  1
    Wait For Line On Uart           can@4000a000.*061.*\\[1\\].*01  testerId=${tester2}  treatAsRegex=true

    Send Frame                      ${tester1}  40  3
    Should Not Be On Uart           can@4000a000.*040.*\\[1\\].*03  testerId=${tester2}  treatAsRegex=true

    Send Frame                      ${tester1}  62  5
    Wait For Line On Uart           can@4000a000.*062.*\\[1\\].*05  testerId=${tester2}  treatAsRegex=true
