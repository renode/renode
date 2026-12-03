*** Settings ***
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+boot_counter\\s+: Boot counter operations
...                                 \\s+message\\s+: Saved message operations

@{BC_COMMANDS}
...                                 \\s+get\\s+: Get boot counter.
...                                 \\s+reset\\s+: Reset boot counter.

@{MSG_COMMANDS}
...                                 \\s+read\\s+: Read saved message.
...                                 \\s+write\\s+: Write new message.

@{SAVED_MSG}
...                                 Saved message is:
...                                 \"test\"

*** Keywords ***
Issue Reboot
    Should Respond With             kernel reboot
    ...                             ${BOOT_BANNER}

Boot Counter Should Be
    [Arguments]                     ${count}
    Should Respond With             flash_store boot_counter get
    ...                             Boot counter = ${count}

*** Test Cases ***
Should List FLASH_STORE Commands
    Prepare Machine
    Should Respond With             flash_store
    ...                             ${COMMANDS}  treatAsRegex=true
    Provides                        MachineBooted

Should Execute FLASH_STORE MESSAGE
    Requires                        MachineBooted
    FOR  ${command}  ${expected}  ${treatAsRegex}  IN
    ...  flash_store message  ${MSG_COMMANDS}  true
    ...  flash_store message write test 0x12345678  New message saved to flash  false
    ...  flash_store message read  ${SAVED_MSG}  false
        Should Respond With             ${command}  ${expected}  treatAsRegex=${treatAsRegex}
    END

Should Verify BOOT_COUNTER
    Prepare Machine
    Should Respond With             flash_store boot_counter
    ...                             ${BC_COMMANDS}  treatAsRegex=true

    Write Line To Uart              flash_store boot_counter reset
    Boot Counter Should Be          0

    Issue Reboot
    Boot Counter Should Be          1

    Issue Reboot
    Boot Counter Should Be          2

    Write Line To Uart              flash_store boot_counter reset
    Boot Counter Should Be          0
