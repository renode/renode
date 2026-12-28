*** Variables ***
# Registers of the SHA accelerator of the ESP32 (ESP-IDF components/soc/esp32/include/soc/hwcrypto_reg.h)
${TEXT}                             0x00
${SHA1_START}                       0x80
${SHA1_CONTINUE}                    0x84
${SHA1_LOAD}                        0x88
${SHA256_START}                     0x90
${SHA256_CONTINUE}                  0x94
${SHA256_LOAD}                      0x98
${SHA384_START}                     0xA0
${SHA384_CONTINUE}                  0xA4
${SHA384_LOAD}                      0xA8
${SHA512_START}                     0xB0
${SHA512_CONTINUE}                  0xB4
${SHA512_LOAD}                      0xB8
# The START, CONTINUE, LOAD and BUSY registers of the four algorithms
${FIRST_COMMAND}                    0x80
${LAST_COMMAND}                     0xBC

# The examples of FIPS 180-4 (NIST's "Examples with Intermediate Values"): a one-block message and, after padding, a
# two-block one for SHA-1 and SHA-256 and another for SHA-384 and SHA-512
${ONE_BLOCK}                        abc
${TWO_BLOCKS_512}                   abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq
${TWO_BLOCKS_1024}                  abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu

*** Keywords ***
Create Machine
    [Arguments]                     ${generation}=ESP32
    Execute Command                 mach create
    Execute Command                 machine LoadPlatformDescriptionFromString "sha: Miscellaneous.ESP32_SHA @ sysbus 0x3FF03000 { generation: ESP32Generation.${generation} }"

Write Register
    [Arguments]                     ${offset}  ${value}
    Execute Command                 sha WriteDoubleWord ${offset} ${value}

Read Register
    [Arguments]                     ${offset}
    ${value}=  Execute Command      sha ReadDoubleWord ${offset}
    ${value}=  Convert To Integer   ${value}
    RETURN                          ${value}

Register Should Be Equal
    [Arguments]                     ${offset}  ${expected}
    ${value}=  Execute Command      sha ReadDoubleWord ${offset}
    Should Be Equal As Integers     ${value}  ${expected}

Pad Message
    [Arguments]                     ${message}  ${block_bytes}
    # As the software pads it (FIPS 180-4 5.1): a 1 bit, zeros, and the length in bits in the last 8 bytes of a 64-byte
    # block or the last 16 bytes of a 128-byte block. Returns the blocks as lists of big-endian words.
    ${length_bytes}=  Evaluate      ${block_bytes} // 8
    ${padded}=  Evaluate            $message.encode() + b"\\x80" + bytes(-(len($message) + 1 + ${length_bytes}) % ${block_bytes}) + (len($message) * 8).to_bytes(${length_bytes}, "big")
    ${blocks}=  Evaluate            [[int.from_bytes($padded[b + i:b + i + 4], "big") for i in range(0, ${block_bytes}, 4)] for b in range(0, len($padded), ${block_bytes})]
    RETURN                          ${blocks}

Read Text
    [Arguments]                     ${words}
    # SHA_TEXT_0..words-1 as a hexadecimal string
    ${hex}=  Set Variable           ${EMPTY}
    FOR  ${i}  IN RANGE  ${words}
        ${word}=  Read Register     ${{ ${TEXT} + 4 * ${i} }}
        ${hex}=  Catenate           SEPARATOR=  ${hex}  ${{ "%08x" % ${word} }}
    END
    RETURN                          ${hex}

Hash Should Be
    [Arguments]                     ${message}  ${start}  ${continue}  ${load}  ${block_bytes}  ${digest_words}  ${expected}
    # The first block with START, every other one with CONTINUE, then LOAD puts the hash into SHA_TEXT
    ${blocks}=  Pad Message         ${message}  ${block_bytes}
    FOR  ${index}  ${block}  IN ENUMERATE  @{blocks}
        FOR  ${i}  ${word}  IN ENUMERATE  @{block}
            Write Register          ${{ ${TEXT} + 4 * ${i} }}  ${word}
        END
        IF  ${index} == 0
            Write Register          ${start}  1
        ELSE
            Write Register          ${continue}  1
        END
    END
    Write Register                  ${load}  1
    ${digest}=  Read Text           ${digest_words}
    Should Be Equal                 ${digest}  ${expected}

*** Test Cases ***
SHA-1 Should Hash The FIPS 180-4 Examples
    Create Machine
    Hash Should Be                  ${ONE_BLOCK}  ${SHA1_START}  ${SHA1_CONTINUE}  ${SHA1_LOAD}  64  5
    ...                             a9993e364706816aba3e25717850c26c9cd0d89d
    Hash Should Be                  ${TWO_BLOCKS_512}  ${SHA1_START}  ${SHA1_CONTINUE}  ${SHA1_LOAD}  64  5
    ...                             84983e441c3bd26ebaae4aa1f95129e5e54670f1

SHA-256 Should Hash The FIPS 180-4 Examples
    Create Machine
    Hash Should Be                  ${ONE_BLOCK}  ${SHA256_START}  ${SHA256_CONTINUE}  ${SHA256_LOAD}  64  8
    ...                             ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
    Hash Should Be                  ${TWO_BLOCKS_512}  ${SHA256_START}  ${SHA256_CONTINUE}  ${SHA256_LOAD}  64  8
    ...                             248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1

SHA-384 Should Hash The FIPS 180-4 Examples
    Create Machine
    # The hash as 64-bit words, the high word first; SHA-384 is the first 12 words of it
    Hash Should Be                  ${ONE_BLOCK}  ${SHA384_START}  ${SHA384_CONTINUE}  ${SHA384_LOAD}  128  12
    ...                             cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7
    Hash Should Be                  ${TWO_BLOCKS_1024}  ${SHA384_START}  ${SHA384_CONTINUE}  ${SHA384_LOAD}  128  12
    ...                             09330c33f71147e83d192fc782cd1b4753111b173b3b05d22fa08086e3b0f712fcc7c71a557e2db966c3e9fa91746039

SHA-512 Should Hash The FIPS 180-4 Examples
    Create Machine
    Hash Should Be                  ${ONE_BLOCK}  ${SHA512_START}  ${SHA512_CONTINUE}  ${SHA512_LOAD}  128  16
    ...                             ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f
    Hash Should Be                  ${TWO_BLOCKS_1024}  ${SHA512_START}  ${SHA512_CONTINUE}  ${SHA512_LOAD}  128  16
    ...                             8e959b75dae313da8cf4f72814fc143f8f7779c6eb9f7fa17299aeadb6889018501d289e4900f7e4331b99dec4b5433ac7d329eeb6dd26545e96e55b874be909

Should Run A Command Only On A Written 1
    Create Machine
    Hash Should Be                  ${ONE_BLOCK}  ${SHA256_START}  ${SHA256_CONTINUE}  ${SHA256_LOAD}  64  8
    ...                             ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad

    # Writes without bit 0 neither begin a hash, nor add the block to it, nor load it into SHA_TEXT
    FOR  ${value}  IN  0  0xFFFFFFFE
        Write Register              ${SHA256_START}  ${value}
        Write Register              ${SHA256_CONTINUE}  ${value}
        Write Register              ${TEXT}  0x5A5A5A5A
        Write Register              ${SHA256_LOAD}  ${value}
        Register Should Be Equal    ${TEXT}  0x5A5A5A5A
    END
    Write Register                  ${SHA256_LOAD}  1
    ${digest}=  Read Text           8
    Should Be Equal                 ${digest}  ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad

    # Every operation completes at once: START, CONTINUE and LOAD read 0, and so does BUSY
    FOR  ${offset}  IN RANGE  ${FIRST_COMMAND}  ${{ ${LAST_COMMAND} + 4 }}  4
        Register Should Be Equal    ${offset}  0
    END

Should Not Support The ESP32-S2 And ESP32-S3
    # Their SHA accelerators have another register layout: SHA_MODE, one START and CONTINUE, and DMA
    Run Keyword And Expect Error    *ESP32S2 is not supported by this model*  Create Machine  ESP32S2
    Run Keyword And Expect Error    *ESP32S3 is not supported by this model*  Create Machine  ESP32S3
