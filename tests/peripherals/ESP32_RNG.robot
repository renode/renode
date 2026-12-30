*** Variables ***
# RNG_DATA, the register of the random number generator of the ESP32 (the TRM's "Random Number Generator" chapter;
# WDEV_RND_REG of ESP-IDF components/soc/esp32/include/soc/wdev_reg.h at its 0x60000000 alias)
${RNG_DATA}                         0x3FF75144
${COUNT}                            16

*** Keywords ***
Create Machine
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString "rng: Miscellaneous.ESP32_RNG @ sysbus ${RNG_DATA}"

Read Numbers
    @{numbers}=  Create List
    FOR  ${i}  IN RANGE  ${COUNT}
        ${number}=  Execute Command  sysbus ReadDoubleWord ${RNG_DATA}
        ${number}=  Convert To Integer  ${number}
        Append To List              ${numbers}  ${number}
    END
    RETURN                          ${numbers}

*** Test Cases ***
Should Give A New Number On Every Read
    Create Machine
    Execute Command                 emulation SetSeed 1
    ${numbers}=  Read Numbers
    ${distinct}=  Evaluate          len(set($numbers))
    Should Be Equal As Integers     ${distinct}  ${COUNT}

Should Repeat The Numbers With The Same Seed
    Create Machine
    Execute Command                 emulation SetSeed 1
    ${first}=  Read Numbers
    Execute Command                 emulation SetSeed 1
    ${second}=  Read Numbers
    Lists Should Be Equal           ${first}  ${second}

    Execute Command                 emulation SetSeed 2
    ${other}=  Read Numbers
    Should Not Be Equal             ${first}  ${other}
