*** Settings ***
Documentation     GDMA memory to memory, and GP-SPI2 master with GDMA and an external Micron MT25Q flash (tests/fw/spi_check): ID through the CPU
...               buffer, sector erase, 256-byte page program sent by DMA, 512-byte read received by DMA.
Resource          ${CURDIR}/esp32c6.resource
Test Timeout      120 seconds

*** Test Cases ***
Should Talk To An External SPI Flash
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/spi_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    SPI id=20bb18    timeout=2
    Wait For Line On Uart    SPI erase done    timeout=1
    Wait For Line On Uart    SPI program done    timeout=1
    Wait For Line On Uart    SPI read errors=0 first=5a last=ff    timeout=1

Should Copy Memory With GDMA
    [Documentation]    esp_async_memcpy (tests/fw/dma_check): 4000 bytes over several descriptors, done interrupt.
    Set ESP32C6 Binaries
    Execute Command    include @tests/platforms/ESP32-C6/dma_check.resc
    Create Terminal Tester    sysbus.uart0    defaultPauseEmulation=True
    Wait For Line On Uart    DMA copy done errors=0    timeout=2
