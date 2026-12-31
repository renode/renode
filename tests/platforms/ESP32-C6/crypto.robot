*** Settings ***
Documentation     SHA and AES accelerators through mbedTLS (tests/fw/crypto_check), published test vectors.
Library           String
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Test Cases ***
Should Pass The Crypto Test Vectors
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/crypto_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    FOR    ${name}    IN    sha1-abc    sha224-abc    sha256-abc
        Wait For Line On Uart    CRYPTO ${name} ok    timeout=2
    END
    ${l}=    Wait For Line On Uart    CRYPTO sha256-long    timeout=2
    ${expected}=    Evaluate    hashlib.sha256(bytes((i * 31 + 7) & 0xFF for i in range(10000))).hexdigest()    modules=hashlib
    Should Contain    ${l.Line}    ${expected}
    FOR    ${name}    IN    aes128-ecb    aes256-ecb    aes128-cbc    aes128-ctr    aes-cbc-roundtrip
        Wait For Line On Uart    CRYPTO ${name} ok    timeout=2
    END
    ${blocks}=    Execute Command    sysbus.sha Blocks
    Should Be True    int($blocks.strip(), 0) > 100    SHA blocks hashed by the model: ${blocks}
