# Like cpu-control.robot, this suite does not use the Renode instance started by
# robot_tests_provider. Each test builds a native host process that hosts its own
# Renode instance, controls the guest's machine through the external control API in
# one scenario of machine_control_host.cpp and reports the result through its exit code.
#
# See native-interface.resource for the variables that select which librenode is used.

*** Settings ***
Resource                            ${CURDIR}/native-interface.resource

*** Keywords ***
Run Machine Control Scenario
    [Arguments]                     ${scenario}
    # The guest counts its starts in RAM, in this struct:
    #     struct data { uint64_t starts, access_request; };
    # The host sets `access_request` to make the guest write to `dut`, the host's device.
    ${program}=                     Catenate  SEPARATOR=${\n}
    ...                             ldr x0, =0x40100000      # volatile struct data *data = (volatile struct data *)0x40100000;
    ...                             ldr x1, [x0]             # data->starts++;
    ...                             add x1, x1, #1
    ...                             str x1, [x0]
    ...                             loop:                    # for(;;) {
    ...                             ldr x2, [x0, #8]         #     if(data->access_request != 0) {
    ...                             cbz x2, loop
    ...                             str xzr, [x0, #8]        #         data->access_request = 0;
    ...                             ldr x3, =0x10000000      #         *(volatile uint64_t *)0x10000000 = 0;
    ...                             str xzr, [x3]            #     }
    ...                             b loop                   # }
    Run Guest Program With Native Host  ${program}  machine_control_host  ${scenario}

*** Test Cases ***
Should Start The Guest Again After A Reset
    Run Machine Control Scenario    reset

Should Report A Reset With Its Virtual Time Before The Guest Starts Again
    Run Machine Control Scenario    reset-callback

Should Reset The Machine While The Emulation Runs Freely
    Run Machine Control Scenario    reset-while-running

Should Reset The Machine While A Device Serves An Access
    # The host's device handler runs on the CPU thread and requests
    # the reset there, while the guest's write is still in progress.
    Run Machine Control Scenario    reset-from-access
