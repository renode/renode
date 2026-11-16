*** Variables ***
${URI}                          https://dl.antmicro.com/projects/renode
${RAM_NATIVE_LINUX}             ${URI}/libVram-Linux-x86_64-12904733885.so-s_2088056-004e8ca045d4505d42f552b12f0408c9eb951e8a
${RAM_NATIVE_WINDOWS}           ${URI}/libVram-Windows-x86_64-12904733885.dll-s_3252274-06f5f9b70593f9d57546c9be97791d70c9762129

*** Keywords ***
Download Native Memory Library
    ${system}=                      Evaluate  platform.system()  modules=platform
    IF  '${system}' == 'Windows'
        ${library_url}=                 Set Variable  ${RAM_NATIVE_WINDOWS}
    ELSE
        ${library_url}=                 Set Variable  ${RAM_NATIVE_LINUX}
    END
    # Download the library once via Python so it survives Clear and both instances use the exact same file.
    # Renode's `Download File` registers downloaded files in the current emulation scope, which deletes them during Clear.
    ${library_file}=                Evaluate  urllib.request.urlretrieve($library_url)[0]  modules=urllib.request
    RETURN                          ${library_file}

Cleanup Downloaded Files
    Evaluate                        urllib.request.urlcleanup()  modules=urllib.request

Create Co-simulated Memory
    [Arguments]                     ${library_file}
    Execute Command                 mach create
    Execute Command                 using sysbus
    Execute Command                 machine LoadPlatformDescriptionFromString 'mem: CoSimulated.CoSimulatedPeripheral @ sysbus <0x20000000, +0x100000> { frequency: 100000000; limitBuffer: 1000 }'
    Execute Command                 mem SimulationFilePathLinux @${library_file}
    Execute Command                 mem SimulationFilePathWindows @${library_file}

Memory Should Equal
    [Arguments]                     ${expected_value}
    ${actual_value}=                Execute Command  mem ReadDoubleWord 0x0
    Should Be Equal As Numbers      ${actual_value}  ${expected_value}

*** Test Cases ***
Instances Binding The Same Library Should Not Share State
    [Tags]                          exclude_osx  exclude_host_aarch64  native_library_state
    ${library_file}=                Download Native Memory Library

    Create Co-simulated Memory      ${library_file}
    Execute Command                 mem WriteDoubleWord 0x0 0xDEADBEEF
    Memory Should Equal             0xDEADBEEF

    Execute Command                 Clear
    Create Co-simulated Memory      ${library_file}
    Memory Should Equal             0x00000000

    [Teardown]                      Cleanup Downloaded Files
