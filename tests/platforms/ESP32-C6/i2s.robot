*** Settings ***
Documentation     I2S with the ESP-IDF example i2s/i2s_basic/i2s_std: TX and RX share I2S0, DOUT and DIN on the
...               same pin (loopback through the GPIO matrix), 16 kHz 32-bit stereo, TX recorded into a WAV file.
Library           OperatingSystem
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Test Cases ***
Should Loop Back And Record The Stream
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/i2s_std.resc
    # Own directory: parallel runs (renode-test -j) must not share the file
    ${WAV_DIR}=    Evaluate    __import__('tempfile').mkdtemp(prefix='esp32c6_i2s_')
    ${WAV_FILE}=    Set Variable    ${WAV_DIR}/i2s_std.wav
    Execute Command    sysbus.i2s StartRecording @${WAV_FILE}
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    i2s_std: The tx channel on I2S0 has been initialized to STD mode successfully    timeout=5
    Wait For Line On Uart    i2s_std: The rx channel on I2S0 has been initialized to STD mode successfully    timeout=5
    Wait For Line On Uart    Write Task: i2s write 2048 bytes    timeout=5
    Wait For Line On Uart    Read Task: i2s read 2048 bytes    timeout=5
    Wait For Line On Uart    [0] 12 [1] 34 [2] 56 [3] 78    timeout=5
    Wait For Line On Uart    [4] 9a [5] bc [6] de [7] f0    timeout=5
    ${rate}=    Execute Command    sysbus.i2s TxSampleRate
    Should Be Equal As Numbers    ${rate.strip()}    16000
    # One second of stream: 16000 frames x 2 slots x 4 bytes, sent by DMA frames of 1920 bytes
    ${before}=    Execute Command    sysbus.i2s TxBytes
    Execute Command    emulation RunFor "1"
    ${after}=    Execute Command    sysbus.i2s TxBytes
    Should Be True    abs(${after.strip()} - ${before.strip()} - 128000) <= 1920
    Execute Command    sysbus.i2s StopRecording
    ${data}=    Evaluate    open($WAV_FILE, "rb").read()
    ${header}=    Evaluate    __import__('struct').unpack('<4sI4s4sIHHIIHH4sI', $data[:44])
    Should Be Equal    ${header}[0]    ${{b'RIFF'}}
    Should Be Equal As Integers    ${header}[6]    2
    Should Be Equal As Integers    ${header}[7]    16000
    Should Be Equal As Integers    ${header}[10]    32
    Should Be Equal As Integers    ${header}[12]    ${{len($data) - 44}}
    Should Be Equal    ${{$data[44:52]}}    ${{bytes.fromhex('123456789abcdef0')}}
    Remove Directory    ${WAV_DIR}    recursive=True
