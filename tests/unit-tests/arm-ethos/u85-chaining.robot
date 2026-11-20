*** Settings ***
Test Setup                          Create NPU Machine
Resource                            u85_npu.resource

*** Variables ***
${OFM_TO_FIFO}                      cmd0(Cmd0.SET_OFM_PRECISION, ofm_precision(OfmPrecision.S8, global_scale=True, storage=Storage.CHAINED))
${OFM_TO_MEMORY}                    cmd0(Cmd0.SET_OFM_PRECISION, ofm_precision(OfmPrecision.S8, global_scale=True))
${IFM_FROM_FIFO}                    cmd0(Cmd0.SET_IFM_PRECISION, ifm_precision(IfmPrecision.S8, storage=Storage.CHAINED))
${IFM2_FROM_FIFO}                   cmd0(Cmd0.SET_IFM2_PRECISION, ifm_precision(IfmPrecision.S8, storage=Storage.CHAINED))
${POOL_IFM}                         [[1, 3, 2, 0], [4, 2, 1, 5], [0, 6, 7, 1], [2, 1, 8, 3]]
${OPERAND_ADDRESS}                  0x2200
${WEIGHT_ADDRESS}                   0x2400
# Standard weight stream (U85 TRM 3.9) for a 1x1 depthwise kernel with weights [2, 5] at 256 MACs with
# a u1x2 microblock: one uncompressed slice of 160 four-bit weights (a 16-channel microblock, then zeros
# up to the 10-position kernel block), the end-of-stream marker, then ones up to 128 bits. 96 bytes.
${DEPTHWISE_WEIGHTS}                [0xFE, 0x04, 0x5C, 0x00, 0x44, 0x0A] + [0x00] * 78 + [0xF0] + [0xFF] * 11

*** Keywords ***
Chain Should Produce
    [Arguments]                     ${inputs}  ${expected}  @{commands}
    ${inputs}=                      Evaluate  ${inputs}
    FOR  ${address}  ${values}  IN  &{inputs}
        Write NPU Values                ${address}  ${values}
    END
    ${words}=                       Build NPU Commands  @{commands}  stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    ${expected}=                    Evaluate  ${expected}
    NPU Output Should Be            ${expected}

*** Test Cases ***
Pool Mode None Cannot Start A Chain
    ${words}=                       Build NPU Commands
    ...                             ${OFM_TO_FIFO}
    ...                             cmd0(Cmd0.OP_POOL, Pooling.NONE)
    ...                             stop()
    Run Command Stream And Check Parse Error  ${words}  the OFM cannot be chained

Resize Cannot Start A Chain
    ${words}=                       Build NPU Commands
    ...                             ${OFM_TO_FIFO}
    ...                             cmd0(Cmd0.OP_RESIZE, Resize.REPLICATE)
    ...                             stop()
    Run Command Stream And Check Parse Error  ${words}  chained OFM storage is not supported

Max Pool Can Start A Chain
    [Documentation]  MAX pool [4 5 / 6 8] goes into FIFO 0; ADD reads it as IFM and adds [10 20 / 30 40].
    Chain Should Produce
    ...                             {${IFM_ADDRESS}: ${POOL_IFM}, ${IFM2_ADDRESS}: [[10, 20], [30, 40]]}
    ...                             [14, 25, 36, 48]
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 4)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_STRIDE, 0b11)
    ...                             ${OFM_TO_FIFO}
    ...                             cmd0(Cmd0.SET_OFM_REGION, 0)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.MAX)
    ...                             ${IFM_FROM_FIFO}
    ...                             cmd0(Cmd0.SET_IFM_REGION, 0)
    ...                             address(Cmd1.SET_IFM2_STRIDE_Y, 2)
    ...                             ${OFM_TO_MEMORY}
    ...                             address(Cmd1.SET_OFM_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.ADD)

Convolution Can Start A Chain
    [Documentation]  1x1 conv with weights from IFM2 (w[ic][oc] = [1 2 / 3 1]) gives pixels (7, 4) and (15, 10)
    ...  in FIFO 0; ADD adds [10 20 / 30 40] from ${OPERAND_ADDRESS}.
    Chain Should Produce
    ...                             {${IFM_ADDRESS}: [[[1, 2], [3, 4]]], ${IFM2_ADDRESS}: [[[1, 2], [3, 1]]], ${OPERAND_ADDRESS}: [[[10, 20], [30, 40]]]}
    ...                             [17, 24, 45, 50]
    ...                             cmd0(Cmd0.SET_IFM_DEPTH_M1, 2 - 1)
    ...                             address(Cmd1.SET_IFM_STRIDE_X, 2)
    ...                             address(Cmd1.SET_IFM2_STRIDE_X, 2)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_DEPTH_M1, 2 - 1)
    ...                             address(Cmd1.SET_OFM_STRIDE_X, 2)
    ...                             ${OFM_TO_FIFO}
    ...                             cmd0(Cmd0.SET_OFM_REGION, 0)
    ...                             cmd0(Cmd0.OP_CONV, 1)  # weights from IFM2
    ...                             ${IFM_FROM_FIFO}
    ...                             cmd0(Cmd0.SET_IFM_REGION, 0)
    ...                             address(Cmd1.SET_IFM2_BASE0, ${OPERAND_ADDRESS})
    ...                             ${OFM_TO_MEMORY}
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.ADD)

Depthwise Convolution Can Start A Chain
    [Documentation]  1x1 depthwise with weights [2, 5] gives pixels (2, 10) and (6, 20) in FIFO 0;
    ...  ADD adds [10 20 / 30 40].
    Chain Should Produce
    ...                             {${IFM_ADDRESS}: [[[1, 2], [3, 4]]], ${IFM2_ADDRESS}: [[[10, 20], [30, 40]]], ${WEIGHT_ADDRESS}: ${DEPTHWISE_WEIGHTS}}
    ...                             [12, 30, 36, 60]
    ...                             cmd0(Cmd0.SET_ACC_FORMAT, accumulator_format(microblock=Microblock.U1X2))
    ...                             cmd0(Cmd0.SET_IFM_DEPTH_M1, 2 - 1)
    ...                             address(Cmd1.SET_IFM_STRIDE_X, 2)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_DEPTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_BLK_DEPTH_M1, 16 - 1)
    ...                             address(Cmd1.SET_OFM_STRIDE_X, 2)
    ...                             address(Cmd1.SET_WEIGHT_BASE, ${WEIGHT_ADDRESS})
    ...                             cmd1(Cmd1.SET_WEIGHT_LENGTH, len(${DEPTHWISE_WEIGHTS}))
    ...                             ${OFM_TO_FIFO}
    ...                             cmd0(Cmd0.SET_OFM_REGION, 0)
    ...                             cmd0(Cmd0.OP_DEPTHWISE)
    ...                             ${IFM_FROM_FIFO}
    ...                             cmd0(Cmd0.SET_IFM_REGION, 0)
    ...                             address(Cmd1.SET_IFM2_STRIDE_X, 2)
    ...                             ${OFM_TO_MEMORY}
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.ADD)

Elementwise Can Start A Chain
    [Documentation]  ADD [1 2 / 3 4] + [10 20 / 30 40] goes into FIFO 0; MUL multiplies it by the scalar 2.
    Chain Should Produce
    ...                             {${IFM_ADDRESS}: [[1, 2], [3, 4]], ${IFM2_ADDRESS}: [[10, 20], [30, 40]]}
    ...                             [22, 44, 66, 88]
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 2)
    ...                             address(Cmd1.SET_IFM2_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_HEIGHT_M1, 2 - 1)
    ...                             address(Cmd1.SET_OFM_STRIDE_Y, 2)
    ...                             ${OFM_TO_FIFO}
    ...                             cmd0(Cmd0.SET_OFM_REGION, 0)
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.ADD)
    ...                             ${IFM_FROM_FIFO}
    ...                             cmd0(Cmd0.SET_IFM_REGION, 0)
    ...                             cmd0(Cmd0.SET_IFM2_PRECISION, ifm_precision(IfmPrecision.S8, storage=Storage.NONE))
    ...                             cmd0(Cmd0.SET_IFM2_BROADCAST, broadcast(scalar=True))
    ...                             scalar(2)
    ...                             ${OFM_TO_MEMORY}
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.MUL)

Chained Output Can Be Read As IFM2
    [Documentation]  MAX pool [4 5 / 6 8] goes into FIFO 2; SUB computes [50 60 / 70 80] minus FIFO 2.
    Chain Should Produce
    ...                             {${IFM_ADDRESS}: ${POOL_IFM}, ${OPERAND_ADDRESS}: [[50, 60], [70, 80]]}
    ...                             [46, 55, 64, 72]
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 4)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_STRIDE, 0b11)
    ...                             ${OFM_TO_FIFO}
    ...                             cmd0(Cmd0.SET_OFM_REGION, 2)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.MAX)
    ...                             address(Cmd1.SET_IFM_BASE0, ${OPERAND_ADDRESS})
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 2)
    ...                             ${IFM2_FROM_FIFO}
    ...                             cmd0(Cmd0.SET_IFM2_REGION, 2)
    ...                             ${OFM_TO_MEMORY}
    ...                             cmd0(Cmd0.SET_OFM_REGION, 0)  # back to memory region 0
    ...                             address(Cmd1.SET_OFM_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.SUB)

Elementwise Operations Can Read And Write The Same FIFO
    [Documentation]  Four chained elementwise operations (the most a chain may hold) reading three IFMs from
    ...  memory (the most it may read), all through FIFO 0: ADD [1 2 / 3 4] + [10 20 / 30 40], MUL by the
    ...  scalar 2, SUB [2 4 / 6 8], each reading FIFO 0 and writing back into it, then ADD the scalar 5 and
    ...  write to memory.
    Chain Should Produce
    ...                             {${IFM_ADDRESS}: [[1, 2], [3, 4]], ${IFM2_ADDRESS}: [[10, 20], [30, 40]], ${OPERAND_ADDRESS}: [[2, 4], [6, 8]]}
    ...                             [25, 45, 65, 85]
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 2)
    ...                             address(Cmd1.SET_IFM2_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_HEIGHT_M1, 2 - 1)
    ...                             address(Cmd1.SET_OFM_STRIDE_Y, 2)
    ...                             ${OFM_TO_FIFO}
    ...                             cmd0(Cmd0.SET_OFM_REGION, 0)
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.ADD)  # [11 22 / 33 44] into FIFO 0
    ...                             ${IFM_FROM_FIFO}
    ...                             cmd0(Cmd0.SET_IFM_REGION, 0)
    ...                             cmd0(Cmd0.SET_IFM2_PRECISION, ifm_precision(IfmPrecision.S8, storage=Storage.NONE))
    ...                             cmd0(Cmd0.SET_IFM2_BROADCAST, broadcast(scalar=True))
    ...                             scalar(2)
    ...                             cmd0(Cmd0.SET_OFM_REGION, 0)
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.MUL)  # FIFO 0 -> [22 44 / 66 88] -> FIFO 0
    ...                             cmd0(Cmd0.SET_IFM_REGION, 0)
    ...                             cmd0(Cmd0.SET_IFM2_PRECISION, ifm_precision(IfmPrecision.S8))
    ...                             cmd0(Cmd0.SET_IFM2_BROADCAST, broadcast())
    ...                             address(Cmd1.SET_IFM2_BASE0, ${OPERAND_ADDRESS})
    ...                             cmd0(Cmd0.SET_OFM_REGION, 0)
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.SUB)  # FIFO 0 -> [20 40 / 60 80] -> FIFO 0
    ...                             cmd0(Cmd0.SET_IFM_REGION, 0)
    ...                             cmd0(Cmd0.SET_IFM2_PRECISION, ifm_precision(IfmPrecision.S8, storage=Storage.NONE))
    ...                             cmd0(Cmd0.SET_IFM2_BROADCAST, broadcast(scalar=True))
    ...                             scalar(5)
    ...                             ${OFM_TO_MEMORY}
    ...                             cmd0(Cmd0.SET_OFM_REGION, 0)  # memory region 0
    ...                             cmd0(Cmd0.OP_ELEMENTWISE, Elementwise.ADD)  # [25 45 / 65 85] to memory
