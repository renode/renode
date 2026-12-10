*** Settings ***
Suite Setup                     Custom Suite Setup
Suite Teardown                  Custom Suite Teardown
Test Teardown                   Custom Test Teardown
Library                         OperatingSystem
Library                         fuse_server.py

*** Variables ***
${UART}                         sysbus.uart0
${DRIVE}                        https://dl.antmicro.com/projects/renode/empty-ext4-filesystem.img-s_33554432-1eb65a808612389cc35a69b81178fbad5708a863
${FS}                           https://dl.antmicro.com/projects/renode/virtio-filesystem-passthrough_hp_uds-s_7318728-f7b60ce9b60c82cede19e798e81971663e1c0ad2
${SCRIPT_BLK}                   ${CURDIR}/../../scripts/single-node/hifive_unleashed.resc
${SCRIPT_FS}                    ${CURDIR}/../../tests/peripherals/virtio-vexriscv.resc
${INPUT}                        Quick Brown Fox Jumps Over the Lazy Dog
${PROMPT}                       #
${SOCK_FILE}                    libfuse-passthrough-hp.sock
${SOCK_PATH}                    ${TEMPDIR}${/}${SOCK_FILE}
${SHARED_FILE}                  testfile
${SHARED_DIR}                   shareddir
${VIRTIOFS_TAG}                 "MySharedDir"
${SYSTEM}=                      Evaluate         platform.system()    modules=platform
${DISK_ID}                      VirtIOBlkIdIdMaxSize
${STRESS_ITERATIONS}=           3475    # Empirical value to reach a descriptor index that overflows MAX_UINT16
${STRESS_SCRIPT}=               SEPARATOR=\n
...                             set -e
...                             for i in $(echo 'for (i=1; i <= ${STRESS_ITERATIONS}; i++) i' | bc); do
...                             echo "$i/${STRESS_ITERATIONS}"
...                             echo "$i" > ${SHARED_DIR}/$i.txt
...                             cat ${SHARED_DIR}/$i.txt > /dev/null
...                             rm ${SHARED_DIR}/$i.txt
...                             done

*** Keywords ***
Custom Suite Setup
    Renode Suite Setup

    ${TEMP_DRIVE}=              Download File    ${DRIVE}
    ${DIR}  ${FILE_NAME}=       Split Path       ${TEMP_DRIVE}
    Copy File                   ${TEMP_DRIVE}    ${TEMPDIR}
    Set Suite Variable          ${DRIVE_PATH}    ${TEMPDIR}${/}${FILE_NAME}
    ${TEMP_FS}=                 Download File    ${FS}
    ${DIR}  ${FILE_NAME}=       Split Path       ${TEMP_FS}
    Copy File                   ${TEMP_FS}       ${TEMPDIR}
    Set Suite Variable          ${FS_PATH}       ${TEMPDIR}${/}${FILE_NAME}
    Run Process                 chmod    +x      ${FS_PATH}

Custom Suite Teardown
    Remove File                 ${DRIVE_PATH}
    Remove File                 ${FS_PATH}
    Renode Suite Teardown

Custom Test Teardown
    Run Process                 rm    ${SOCK_PATH}
    Renode Test Teardown

Create Machine VirtIOBlock
    Execute Command             $fdt=@https://dl.antmicro.com/projects/renode/virtio-hifive_unleashed.dtb-s_10640-08834542504afb748827fdca52515f156e971d5f
    Execute Script              ${SCRIPT_BLK}
    Execute Command             machine LoadPlatformDescriptionFromString 'virtioblk: Storage.VirtIOBlockDevice @ sysbus 0x100d0000 { diskId: "${DISK_ID}WithExtra"; IRQ -> plic@50 }'

Create Machine VirtIOFS
    Execute Command             $platform=@tests/peripherals/virtio-platform.repl
    Execute Command             $img=@https://dl.antmicro.com/projects/renode/virtio-filesystem-image-s_8448188-414604e8f64c41ebdbffe0f9ae7525c20bb1b124
    Execute Command             $dtb=@https://dl.antmicro.com/projects/renode/virtio-filesystem-rv32.dtb-s_1806-b2ad3ecaf517c6a6781d1cbb48eff6fca7972094
    Execute Command             $osbi=@https://dl.antmicro.com/projects/renode/litex_vexriscv_smp--opensbi.bin-s_45360-dcfe5f7b149bd1e0232609d87fb698f95f5e33c4
    Execute Command             $rootfs=@https://dl.antmicro.com/projects/renode/virtio-filesystem-rootfs.cpio-s_39962112-95a3591d189699f21b988b036a9843c882d8e42f
    Execute Command             $sock_path=@${SOCK_PATH}
    Execute Command             $virtiofs_tag=${VIRTIOFS_TAG}
    Execute Script              ${SCRIPT_FS}

Setup Machine VirtIOBlock
    Wait For Prompt On Uart     buildroot login:
    Write Line To Uart          root
    Wait For Prompt On Uart     Password:
    Write Line To Uart          root             waitForEcho=false
    Wait For Prompt On Uart     ${PROMPT}
    Execute Command             virtioblk LoadImage @${DRIVE_PATH} true
    Wait For Prompt On Uart     ${PROMPT}
    # Suppress messages from kernel space to avoid interleaved messages while UartTester waits for a line
    Write Line To Uart          dmesg -n 1
    Wait For Prompt On Uart     ${PROMPT}
    Write Line To Uart          mkdir /mnt/drive
    Wait For Prompt On Uart     ${PROMPT}
    Write Line To Uart          mount /dev/vda /mnt/drive
    Wait For Prompt On Uart     ${PROMPT}

Setup Machine VirtIOFS
    Wait For Prompt On Uart     buildroot login: 
    Write Line To Uart          root
    Wait For Line On Uart       root login on 'console'
    Wait For Prompt On Uart     ${PROMPT}
    # Suppress messages from kernel space to avoid interleaved messages while UartTester waits for a line
    Write Line To Uart          dmesg -n 1
    Wait For Prompt On Uart     ${PROMPT}
    Write Line To Uart          mkdir ${SHARED_DIR}
    Wait For Prompt On Uart     ${PROMPT}
    Write Line To Uart          mount -t virtiofs ${VIRTIOFS_TAG} ${SHARED_DIR}
    Wait For Prompt On Uart     ${PROMPT}

Setup Shared Directory
    Create Directory            ${SHARED_DIR}
    Create File                 ${SHARED_DIR}/${SHARED_FILE}    ${INPUT}

*** Test Cases ***
Read Shared Directory
    [Tags]                      exclude_windows    exclude_osx  exclude_host_aarch64
    # Unix domain sockets

    Setup Shared Directory
    ${FS_PROCESS}=              Start Process    ${FS_PATH}    ${SHARED_DIR}    --socket    ${SOCK_PATH}

    Create Machine VirtIOFS
    Create Terminal Tester      ${UART}
    Start Emulation
    
    Setup Machine VirtIOFS
    Write Line To Uart          ls -al ${SHARED_DIR}
    Wait For Prompt On Uart     ${PROMPT}
    Write Line To Uart          cat ${SHARED_DIR}/${SHARED_FILE}
    Wait For Prompt On Uart     ${INPUT}
    Terminate Process           ${FS_PROCESS}    kill=true

Should Boot
    Create Machine VirtIOBlock
    Create Terminal Tester      ${UART}

    Create Log Tester               0

    Start Emulation
    
    Setup Machine VirtIOBlock

    Write Line To Uart          cat /sys/block/vda/serial; echo
    Wait For Line On Uart       ^${DISK_ID}$  treatAsRegex=true  # Only value on the whole line so it has no more bytes than expected

    Write Line To Uart          echo ${INPUT} > /mnt/drive/file
    Wait For Prompt On Uart     ${PROMPT}
    Write Line To Uart          cat /mnt/drive/file
    Wait For Line On Uart       ${INPUT}
    Wait For Prompt On Uart     ${PROMPT}
    Write Line To Uart          umount /dev/vda
    Wait For Prompt On Uart     ${PROMPT}

    Should Not Be In Log        virtioblk   timeout=0    level=Error
    # We encountered data corruption when closing the emulation right after `umount`.
    # Although `umount` should wait for all write operations on the device to finish, we noticed writes even after the prompt in bash is printed.
    # Surprisingly even using `sync; sync` doesn't help here.
    # As a workaround let's include sleep, but this should be fixed later.
    Sleep                       5s

Should Be Persistent
    Create Machine VirtIOBlock
    Create Terminal Tester      ${UART}
    Start Emulation
    
    Setup Machine VirtIOBlock 
    Write Line To Uart          cat /mnt/drive/file
    Wait For Line On Uart       ${INPUT}
    Wait For Prompt On Uart     ${PROMPT}
    Write Line To Uart          umount /dev/vda
    Wait For Prompt On Uart     ${PROMPT}

Default Disk Id Should Be Peripheral Name
    Execute Command     mach create
    Execute Command     machine LoadPlatformDescriptionFromString "blk: Storage.VirtIOBlockDevice @ sysbus 0x1000"
    ${diskId}=          Execute Command     blk DiskId
    Should Be Equal     ${diskId.strip()}   machine-0.blk

Disk Id Argument Should Be Disk Id
    Execute Command     mach create
    Execute Command     machine LoadPlatformDescriptionFromString "blk: Storage.VirtIOBlockDevice @ sysbus 0x1000 { diskId:\\"MYDISK\\"}"
    ${diskId}=          Execute Command     blk DiskId
    Should Be Equal     ${diskId.strip()}   MYDISK

Non ASCII Default Disk Id Should Be Encoded As ASCII
    Create Log Tester   0
    Execute Command     mach create
    Execute Command     machine LoadPlatformDescriptionFromString "blké: Storage.VirtIOBlockDevice @ sysbus 0x1000"
    ${diskId}=          Execute Command     blké DiskId
    Should Be Equal     ${diskId.strip()}   machine-0.blk?
    Wait For Log Entry  contains non-ASCII characters, they will be replaced with '?'

Non ASCII Disk Id Should Be Encoded As ASCII
    Create Log Tester   0
    Execute Command     mach create
    Execute Command     machine LoadPlatformDescriptionFromString "blk: Storage.VirtIOBlockDevice @ sysbus 0x1000 { diskId:\\"MYéDISK\\"}"
    ${diskId}=          Execute Command     blk DiskId
    Should Be Equal     ${diskId.strip()}   MY?DISK
    Wait For Log Entry  contains non-ASCII characters, they will be replaced with '?'

Should Handle A Lot Of IO Operations
    [Tags]                      exclude_windows    exclude_osx  exclude_host_aarch64
    # Unix domain sockets

    Setup Shared Directory
    ${FS_PROCESS}=              Start Process    ${FS_PATH}    ${SHARED_DIR}    --socket    ${SOCK_PATH}

    Create Machine VirtIOFS
    Create Terminal Tester      ${UART}     timeout=600
    Start Emulation

    Setup Machine VirtIOFS
    Write Line To Uart          ls -al ${SHARED_DIR}
    Wait For Prompt On Uart     ^${PROMPT}$     treatAsRegex=true
    Create File                 ${SHARED_DIR}/script.sh    ${STRESS_SCRIPT}
    Write Line To Uart          cat ${SHARED_DIR}/script.sh
    Wait For Prompt On Uart     ${PROMPT}

    Write Line To Uart          sh ${SHARED_DIR}/script.sh
    Wait For Prompt On Uart     ^${PROMPT}$     treatAsRegex=true

    Write Line To Uart          echo $?
    Wait For Line On Uart       ^0$     treatAsRegex=true

    Terminate Process           ${FS_PROCESS}    kill=true

Should Gracefully Handle Closed Socket
    [Tags]                      exclude_windows    exclude_osx  exclude_host_aarch64   # Unix domain sockets
    # If there is something wrong in socket handling, Renode might be stuck. Let's use a small
    # timeout to detect such issues sooner.
    [Timeout]                   5min

    ${SERVER} =                 Start Fuse Server   ${SOCK_PATH}
    Create Machine VirtIOFS
    ${CONN} =                   Wait For Fuse Client    ${SERVER}

    Create Terminal Tester      ${UART}
    Setup Machine VirtIOFS

    Get Fuse Message    ${CONN}             timeout=10
    Send Data           ${CONN}     foo     timeout=10
    Send Data           ${CONN}     bar     timeout=10

    Create Log Tester               0
    Close Fuse Client Socket    ${CONN}
    Wait For Log Entry    Socket closed (6 bytes received
