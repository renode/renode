*** Settings ***
Test Template                       Prepare Machine And Execute Command
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 \\s+scan\\s+: Scan I2C devices
...                                 \\s+recover\\s+: Recover I2C bus
...                                 \\s+read\\s+: Read bytes from an I2C device
...                                 \\s+read_byte\\s+: Read a byte from an I2C device
...                                 \\s+direct_read\\s+: Read byte stream directly from an I2C device without writing a
...                                 \\s+write\\s+: Write bytes to an I2C device
...                                 \\s+write_byte\\s+: Write a byte to an I2C device
...                                 \\s+speed\\s+: Configure I2C bus speed

@{SCAN}
...                                 00:\\s+-- -- -- -- -- -- -- -- -- -- -- --
...                                 10: 10 -- -- -- -- -- -- -- -- -- -- -- -- -- 1e --
...                                 20: -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- --
...                                 30: -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- --
...                                 40: -- -- -- -- -- -- -- -- 48 -- -- -- -- -- -- --
...                                 50: -- -- -- -- -- -- -- -- -- -- -- -- -- 5d -- --
...                                 60: -- -- -- -- -- -- -- -- -- -- 6a -- -- -- -- --
...                                 70: -- -- -- -- -- -- -- --

*** Keywords ***
Read Byte From Sensor
    [Arguments]                     ${deviceAddr}
    ...                             ${regAddr}
    ...                             ${result}
    Should Respond With             i2c read_byte i2c@40005400 ${deviceAddr} ${regAddr}
    ...                             Output: ${result}

Write To Sensor And Verify
    [Arguments]                     ${slaveAddr}
    ...                             ${registerAddr}
    ...                             ${valueWritten}
    ...                             ${valueExpected}
    Write Line To Uart              i2c write i2c@40005400 ${slaveAddr} ${registerAddr} ${valueWritten}
    Read Byte From Sensor           ${slaveAddr}  ${registerAddr}  0x${valueExpected}

Set Sensor Property
    [Arguments]                     ${command}
    Execute Command                 ${command}
    Execute Command                 emulation RunFor "1"

*** Test Cases ***
Should List I2C Commands
                                    i2c  ${COMMANDS}  treatAsRegex=true

Should Execute I2C SCAN
                                    i2c scan i2c@40005400  ${SCAN}  treatAsRegex=true

Should Fail I2C RECOVER
                                    i2c recover i2c@40005400  I2C: Bus recovery failed (err -88)

Should Execute I2C READ
    [Template]                      NONE
    Prepare Machine
    Should Respond With             i2c read i2c@40005400 48 0
    ...                             00000000: 00.*  treatAsRegex=true
    Set Sensor Property             i2c1.tmp108 Temperature 0x19
    Should Respond With             i2c read i2c@40005400 48 0
    ...                             00000000: 19.*  treatAsRegex=true

Should Read Byte From Sensors
    [Template]                      NONE
    Prepare Machine
    FOR  ${sensorProp}  ${slaveAddr}  ${registerAddr}  ${valueWritten}  ${valueExpected}  IN
    ...  tmp108 Temperature  48  0  19  19
    ...  iis2mdc MagneticFluxDensityX  1e  68  ffff  b4
    ...  lps25hb Pressure  5d  2a  3e8  3e
    ...  veml7700 Illuminance  10  4  2345  14
    ...  lsm6dso DefaultAngularRateX  6a  22  ab  57
        Read Byte From Sensor           ${slaveAddr}  ${registerAddr}  0x0
        Set Sensor Property             i2c1.${sensorProp} 0x${valueWritten}
        Read Byte From Sensor           ${slaveAddr}  ${registerAddr}  0x${valueExpected}
    END

Should Write To Sensors And Verify
    [Template]                      NONE
    Prepare Machine
    FOR  ${slaveAddr}  ${registerAddr}  ${valueWritten}  ${valueExpected}  IN
    ...  48  3  7e  7e  # TMP108
    ...  10  1  ab  ab  # VEML7700
    ...  1e  60  ab  3  # IIS2MDC
    ...  6a  11  ab  aa  # LSM6DSO
    ...  5d  30  ab  ab  # LPS25HB
        Write To Sensor And Verify      ${slaveAddr}  ${registerAddr}  ${valueWritten}  ${valueExpected}
    END

Should Write Byte To Sensors And Verify
    [Template]                      NONE
    Prepare Machine
    Write Line To Uart              i2c write_byte i2c@40005400 48 3 7d
    Read Byte From Sensor           48  3  0x7d

Should Fail I2C SPEED
                                    i2c speed i2c@40005400 100  I2C: Failed to configure device: i2c@40005400
