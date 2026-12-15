# Like native-interface.robot, this suite does not use the Renode instance started by
# robot_tests_provider. Each test builds a native host process that hosts its own Renode instance,
# serves the guest's bus accesses as a device model through the external control API and reports
# the result through its exit code.
#
# See native-interface.resource for the variables that select which librenode is used.

*** Settings ***
Resource                            ${CURDIR}/native-interface.resource

*** Test Cases ***
Should Serve Guest Accesses Through Native Bus Handlers
    [Tags]                          basic-tests
    ${program}=                     Catenate  SEPARATOR=${\n}
    ...                             mov x0, #0x10000000      # volatile uint32_t *dut = (volatile uint32_t *)0x10000000;
    ...                             ldr w1, =0xdeadbeef      # uint32_t expected = 0xdeadbeef;
    ...                             str w1, [x0]             # dut[REGISTER_SCRATCH] = expected;
    ...                             ldr w2, [x0]             # uint32_t actual = dut[REGISTER_SCRATCH];
    ...                             cmp w1, w2               # uint32_t passed = actual == expected;
    ...                             cset w3, eq
    ...                             str w3, [x0, #4]         # dut[REGISTER_TEST_END] = passed;
    ...                             halt:
    ...                             wfi                      # for(;;) { wait_for_interrupt(); }
    ...                             b halt
    Run Guest Program With Native Host  ${program}  bus_handlers_host

Should Take An External Abort When A Native Bus Handler Fails
    # The host fails each access to its error-triggering register. The CPU starts in EL3, and its
    # exception handler reports each abort to the host, which checks the abort. The handler then
    # returns to the instruction after the failed access.
    ${program}=                     Catenate  SEPARATOR=${\n}
    ...                             mov x0, #0x10000000      # volatile uint32_t *dut = (volatile uint32_t *)0x10000000;
    ...                             adr x1, vectors          # Point the CPU at the exception vector table
    ...                             msr vbar_el3, x1
    ...                             ldr w2, [x0, #8]         # uint32_t value = dut[REGISTER_TRIGGER_ERROR];
    ...                             str w2, [x0, #8]         # dut[REGISTER_TRIGGER_ERROR] = value;
    ...                             mov w3, #1               # dut[REGISTER_TEST_END] = 1;
    ...                             str w3, [x0, #4]
    ...                             halt:
    ...                             wfi                      # for(;;) { wait_for_interrupt(); }
    ...                             b halt
    # The exception handler.
    ...                             .balign 0x800            # VBAR_EL3 needs a table aligned to 2 KiB
    ...                             vectors:
    ...                             .skip 0x200              # Skip to the table entry for synchronous exceptions in EL3
    ...                             str wzr, [x0, #0xc]      # dut[REGISTER_ABORTED] = 0;
    ...                             mrs x4, elr_el3          # ELR_EL3 += 4;
    ...                             add x4, x4, #4
    ...                             msr elr_el3, x4
    ...                             eret
    Run Guest Program With Native Host  ${program}  bus_error_host

Should Pass GPIO States Between The Guest And A Native Device
    # Each change takes effect at the next synchronization point, so the guest waits for each
    # change, and a change that never arrives makes the host time out.
    ${program}=                     Catenate  SEPARATOR=${\n}
    ...                             mov x0, #0x10000000      # volatile uint32_t *dut = (volatile uint32_t *)0x10000000;
    ...                             ldr x1, =0x10001000      # volatile uint32_t *gpio = (volatile uint32_t *)0x10001000;
    ...                             ldr x2, =0x40100000      # volatile uint32_t *data = (volatile uint32_t *)0x40100000;
    # Latch rising edges of the GPIO input, so that the guest can't miss the host's pulse.
    ...                             mov w3, #1
    ...                             str w3, [x1, #0x28]      # gpio[GPIO_INTTYPESET] = 1;
    ...                             str w3, [x1, #0x30]      # gpio[GPIO_INTPOLSET] = 1;
    # The host serves this write by writing a word into RAM and pulsing the GPIO input.
    ...                             str w3, [x0, #8]         # dut[REGISTER_START] = 1;
    # The guest waits for the latched rising edge and then checks the word.
    ...                             wait_edge:               # while(!(gpio[GPIO_INTSTATUS] & 1)) {}
    ...                             ldr w4, [x1, #0x38]
    ...                             tbz w4, #0, wait_edge
    ...                             ldr w5, [x2]             # uint32_t passed = *data == 0xcafe0001;
    ...                             ldr w6, =0xcafe0001
    ...                             cmp w5, w6
    ...                             cset w7, eq
    # The guest pulses a GPIO output. The host's state change callback saves each new state, and
    # the guest reads a DUT register until it returns that state.
    ...                             mov w4, #2               # gpio[GPIO_OUTENSET] = 1 << 1;
    ...                             str w4, [x1, #0x10]
    ...                             str w4, [x1, #4]         # gpio[GPIO_DATAOUT] = 1 << 1;
    ...                             wait_high:               # while(dut[REGISTER_OUTPUT_STATE] != 1) {}
    ...                             ldr w4, [x0, #0x10]
    ...                             cmp w4, #1
    ...                             b.ne wait_high
    ...                             str wzr, [x1, #4]        # gpio[GPIO_DATAOUT] = 0;
    ...                             wait_low:                # while(dut[REGISTER_OUTPUT_STATE] != 0) {}
    ...                             ldr w4, [x0, #0x10]
    ...                             cbnz w4, wait_low
    ...                             str w7, [x0, #4]         # dut[REGISTER_TEST_END] = passed;
    ...                             halt:                    # for(;;) { wait_for_interrupt(); }
    ...                             wfi
    ...                             b halt
    Run Guest Program With Native Host  ${program}  gpio_host
