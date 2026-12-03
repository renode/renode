*** Settings ***
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+dump\\s+: Usage:
...                                 \\s+load\\s+: Usage:

@{DUMP_EMPTY}
...                                 20000000: 00 00 00 00 00 00 00 00\\s+00 00 00 00 00 00 00 00 |........ ........|
...                                 20000010: 00 00 00 00 00 00 00 00\\s+00 00 00 00 00 00 00 00 |........ ........|
...                                 20000020: 00 00 00 00 00 00 00 00\\s+00 00 00 00 00 00 00 00 |........ ........|

@{DUMP_RENODE}
...                                 20000000: 52 65 6e 6f 64 65 0a 00\\s+00 00 00 00 00 00 00 00 |Renode.. ........|
...                                 20000010: 00 00 00 00 00 00 00 00\\s+00 00 00 00 00 00 00 00 |........ ........|
...                                 20000020: 00 00 00 00 00 00 00 00\\s+00 00 00 00 00 00 00 00 |........ ........|

@{LOAD_INPUT}
...                                 4c6f72656d20697073756d20646f6c6f722073697420616d65742c20636f
...                                 6e73656374657475722061646970697363696e6720656c69742e204e616d
...                                 207363656c65726973717565206d617572697320657420646f6c6f722063
...                                 6f6d6d6f646f2070656c6c656e7465737175652e2050686173656c6c7573
...                                 2066696e6962757320706f7375657265206d657475732076656c206d6f6c
...                                 65737469652e2050726f696e206964207175616d206c65637475732e0a

*** Keywords ***
Send Escape Sequence
    Write Code On Uart              24  # Ctrl+X
    Write Code On Uart              17  # Ctrl+Q

*** Test Cases ***
Should List DEVMEM Commands
    Prepare Machine
    Should Respond With             devmem
    ...                             ${COMMANDS}  treatAsRegex=true
    Provides                        MachineBooted

Should Execute DEVMEM
    Requires                        MachineBooted
    FOR  ${command}  ${expected}  IN
    ...  devmem 0x20000000 32  Read value 0
    ...  devmem 0x20000000 32 0x12345678  Writing value 0x12345678
    ...  devmem 0x20000000 32  Read value 0x12345678
        Should Respond With             ${command}  ${expected}
    END

Should Execute DEVMEM DUMP
    Requires                        MachineBooted
    Should Respond With             devmem dump -a 0x20000000 -s 48
    ...                             ${DUMP_EMPTY}  treatAsRegex=true

Should Execute DEVMEM LOAD
    Requires                        MachineBooted
    Should Respond With             devmem load -e 0x20000000
    ...                             press ctrl-x ctrl-q to escape
    Write To Uart                   52656e6f64650a
    Send Escape Sequence
    Wait For Line On Uart           Number of bytes read: 7
    Should Respond With             devmem dump -a 0x20000000 -s 48
    ...                             ${DUMP_RENODE}  treatAsRegex=true

Should Load Long Message With DEVMEM LOAD
    Requires                        MachineBooted
    Should Respond With             devmem load -e 0x20000000
    ...                             press ctrl-x ctrl-q to escape
    FOR  ${line}  IN  @{LOAD_INPUT}
        Write To Uart                   ${line}
    END
    Send Escape Sequence
    Wait For Line On Uart           Number of bytes read: 179
