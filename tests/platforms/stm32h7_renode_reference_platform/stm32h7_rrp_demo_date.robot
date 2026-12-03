*** Settings ***
Test Template                       Prepare Machine And Execute Command
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+set\\s+: \\[Y-m-d\\] <H:M:S>
...                                 \\s+get\\s+: \\[none\\]

*** Test Cases ***
Should List DATE Commands
                                    date  ${COMMANDS}  treatAsRegex=true

Should Execute DATE GET
                                    date get  1970-01-01 00:00:0\\d UTC  treatAsRegex=true

Should Execute DATE SET
                                    date set 2026-09-23 13:36:00  2026-09-23 13:36:0\\d UTC  treatAsRegex=true
