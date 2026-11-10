*** Variables ***
${PROJECT_URL}                      https://dl.antmicro.com/projects/renode

${PROMPT}                           \#${SPACE}
${UART}                             sysbus.uart0

${TESTED_DEVICE_PATH}               pcieHost.pcieSwitch0.pcieSwitch0_egress_port_0.pcieSwitch1.pcieSwitch1_egress_port_0.pcieMem2

@{BAR_WINDOWS}                      |<0x00800000, 0x008001FF>|ARM Cortex-A53 with PCIe.pcieMem2|
...  |<0x00800200, 0x008003FF>|ARM Cortex-A53 with PCIe.pcieMem2|
...  |<0x00800400, 0x008005FF>|ARM Cortex-A53 with PCIe.pcieMem2|
...  |<0x00800600, 0x008007FF>|ARM Cortex-A53 with PCIe.pcieMem2|
...  |<0x00800800, 0x008009FF>|ARM Cortex-A53 with PCIe.pcieMem2|
...  |<0x00800A00, 0x00800BFF>|ARM Cortex-A53 with PCIe.pcieMem2|
...  |<0x00900000, 0x009001FF>|ARM Cortex-A53 with PCIe.pcieMem3|
...  |<0x00900200, 0x009003FF>|ARM Cortex-A53 with PCIe.pcieMem3|
...  |<0x00900400, 0x009005FF>|ARM Cortex-A53 with PCIe.pcieMem3|
...  |<0x00900600, 0x009007FF>|ARM Cortex-A53 with PCIe.pcieMem3|
...  |<0x00900800, 0x009009FF>|ARM Cortex-A53 with PCIe.pcieMem3|
...  |<0x00900A00, 0x00900BFF>|ARM Cortex-A53 with PCIe.pcieMem3|
...  |<0x00A00000, 0x00A001FF>|ARM Cortex-A53 with PCIe.pcieMem4|
...  |<0x00A00200, 0x00A003FF>|ARM Cortex-A53 with PCIe.pcieMem4|
...  |<0x00A00400, 0x00A005FF>|ARM Cortex-A53 with PCIe.pcieMem4|
...  |<0x00A00600, 0x00A007FF>|ARM Cortex-A53 with PCIe.pcieMem4|
...  |<0x00A00800, 0x00A009FF>|ARM Cortex-A53 with PCIe.pcieMem4|
...  |<0x00A00A00, 0x00A00BFF>|ARM Cortex-A53 with PCIe.pcieMem4|
...  |<0x00B00000, 0x00B001FF>|ARM Cortex-A53 with PCIe.pcieMem5|
...  |<0x00B00200, 0x00B003FF>|ARM Cortex-A53 with PCIe.pcieMem5|
...  |<0x00B00400, 0x00B005FF>|ARM Cortex-A53 with PCIe.pcieMem5|
...  |<0x00B00600, 0x00B007FF>|ARM Cortex-A53 with PCIe.pcieMem5|
...  |<0x00B00800, 0x00B009FF>|ARM Cortex-A53 with PCIe.pcieMem5|
...  |<0x00B00A00, 0x00B00BFF>|ARM Cortex-A53 with PCIe.pcieMem5|
...  |<0x00C00000, 0x00C001FF>|ARM Cortex-A53 with PCIe.pcieMem1|
...  |<0x00C00200, 0x00C003FF>|ARM Cortex-A53 with PCIe.pcieMem1|
...  |<0x00C00400, 0x00C005FF>|ARM Cortex-A53 with PCIe.pcieMem1|
...  |<0x00C00600, 0x00C007FF>|ARM Cortex-A53 with PCIe.pcieMem1|
...  |<0x00C00800, 0x00C009FF>|ARM Cortex-A53 with PCIe.pcieMem1|
...  |<0x00C00A00, 0x00C00BFF>|ARM Cortex-A53 with PCIe.pcieMem1|

*** Keywords ***
Load Platform
    Execute Command                 i @scripts/single-node/cortex-a53-linux-pcie.resc

    Create Terminal Tester          ${UART}  defaultPauseEmulation=True   timeout=15
    Create Log Tester               5

Wait For Linux Shell And Login
    # Wait for Linux to boot up and log into the shell
    Wait For Prompt On Uart         buildroot login:  timeout=25
    Write Line To Uart              root
    Wait For Prompt On Uart         ${PROMPT}

*** Test Cases ***
Should Initialize Controller
    Load Platform

    Wait For Line On Uart           dw-pcie 10000000.pcie: iATU: unroll T, 8 ob, 8 ib, align 4K, limit 1024G
    Wait For Line On Uart           dw-pcie 10000000.pcie: PCIe Gen.6 x16 link up
    Wait For Line On Uart           dw-pcie 10000000.pcie: PCI host bridge to bus 0000:00

    Provides                        driver-loaded

Should Assign BARs
    Requires                        driver-loaded

    # Test only BAR0 of all peripherals
    # If BAR allocation fails, it will fail for all BARs immediately
    Wait For Line On Uart           pci 0000:05:00.0: BAR 0 [mem 0x14000000-0x140001ff pref]: assigned
    Wait For Line On Uart           pci 0000:06:00.0: BAR 0 [mem 0x14100000-0x141001ff pref]: assigned
    Wait For Line On Uart           pci 0000:07:00.0: BAR 0 [mem 0x14200000-0x142001ff pref]: assigned
    Wait For Line On Uart           pci 0000:08:00.0: BAR 0 [mem 0x14300000-0x143001ff pref]: assigned
    Wait For Line On Uart           pci 0000:09:00.0: BAR 0 [mem 0x14400000-0x144001ff pref]: assigned

    Provides                        bar-assigned

Should List Devices
    Requires                        bar-assigned

    Wait For Linux Shell And Login

    # -PP displays full bus path, allowing us to test topology
    # without printing the tree via -t
    Write Line To Uart              lspci -PP

    Wait For Line On Uart           00:00.0 PCI bridge: Synopsys, Inc. Device c0de
    Wait For Line On Uart           00:00.0/01:00.0 PCI bridge: Device 5245:bbb0
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0 PCI bridge: Device 5245:bbb0
    Wait For Line On Uart           00:00.0/01:00.0/02:01.0 PCI bridge: Device 5245:bbb0
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0/03:00.0 PCI bridge: Device 5245:bbb0
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0/03:00.0/04:00.0 PCI bridge: Device 5245:bbb0
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0/03:00.0/04:01.0 PCI bridge: Device 5245:bbb0
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0/03:00.0/04:02.0 PCI bridge: Device 5245:bbb0
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0/03:00.0/04:03.0 PCI bridge: Device 5245:bbb0
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0/03:00.0/04:00.0/05:00.0 Mass storage controller: Device 5245:ccc2
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0/03:00.0/04:01.0/06:00.0 Mass storage controller: Device 5245:ccc3
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0/03:00.0/04:02.0/07:00.0 Mass storage controller: Device 5245:ccc4
    Wait For Line On Uart           00:00.0/01:00.0/02:00.0/03:00.0/04:03.0/08:00.0 Mass storage controller: Device 5245:ccc5
    Wait For Line On Uart           00:00.0/01:00.0/02:01.0/09:00.0 Mass storage controller: Device 5245:ccc1
    Wait For Prompt On Uart         ${PROMPT}

Should Check Internal BAR Map
    Requires                        bar-assigned

    ${bars}=  Execute Command       pcieHost PrintBars

    FOR  ${window}  IN  @{BAR_WINDOWS}
        Should Contain                  ${bars}  ${window}
    END

Should Write to Memory And Read Zeroes
    Requires                        bar-assigned

    # The device doesn't have the memory space enabled, so the write will not succeed

    # Address that is mapped into BAR0 of the connected EP
    Execute Command                 sysbus WriteDoubleWord 0x14000004 0x21
    ${val}=  Execute Command        sysbus ReadDoubleWord 0x14000004
    Should Be Equal As Integers     ${val}    0x0
    # Check by directly reading through the BAR
    ${val}=  Execute Command        ${TESTED_DEVICE_PATH} MemoryReadDoubleWord 0 0x4
    Should Be Equal As Integers     ${val}    0x0

Should Enable Memory Device
    Requires                        bar-assigned

    Wait For Linux Shell And Login

    Write Line To Uart              echo 1 > /sys/bus/pci/devices/0000:05:00.0/enable
    Wait For Line On Uart           pci 0000:01:00.0: enabling device (0000 -> 0002)
    Wait For Line On Uart           pci 0000:02:00.0: enabling device (0000 -> 0002)
    Wait For Line On Uart           pci 0000:03:00.0: enabling device (0000 -> 0002)
    Wait For Line On Uart           pci 0000:04:00.0: enabling device (0000 -> 0002)
    Wait For Line On Uart           pci 0000:05:00.0: enabling device (0000 -> 0002)
    Wait For Prompt On Uart         ${PROMPT}

    Provides                        device-enabled

Should Write to Memory And Read Back
    Requires                        device-enabled

    # Address that is mapped into BAR0 of the connected EP
    Execute Command                 sysbus WriteDoubleWord 0x14000004 0x21
    ${val}=  Execute Command        sysbus ReadDoubleWord 0x14000004
    Should Be Equal As Integers     ${val}    0x21
    # Check by directly reading through the BAR
    ${val}=  Execute Command        ${TESTED_DEVICE_PATH} MemoryReadDoubleWord 0 0x4
    Should Be Equal As Integers     ${val}    0x21
