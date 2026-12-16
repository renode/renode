*** Settings ***
Test Setup                          Create NPU Machine
Resource                            u85_npu.resource

*** Variables ***
# Scale and bias stream at 0x2200. With the default 256 MACs and microblock u1x1, one channel set
# is align_up(256 / 8, 16) = 32 records of 10 bytes (TRM 3.7.1).
${SCALE_BASE}                       ${0x2200}
${SCALE_SET_BYTES}                  ${320}
@{SCALE_STREAM}                     address(Cmd1.SET_SCALE_BASE, ${SCALE_BASE})
...                                 address(Cmd1.SET_SCALE_LENGTH, ${SCALE_SET_BYTES})

*** Keywords ***
NPU Int8 Output Should Be
    [Arguments]                     ${expected}
    # The resource reads the OFM back as unsigned bytes, so compare int8 values by their bytes.
    ${bytes}=                       Evaluate  [value & 0xFF for value in $expected]
    NPU Output Should Be            ${bytes}

Write Scale Records
    [Arguments]                     ${records}  ${accumulator_bits}=32
    # (bias, scale, shift) records (TRM 3.7.3). The rest of the channel set is the zero RAM that
    # follows, which is how the TRM encodes unused records.
    ${words}=                       Pack Scale Records  ${records}  accumulator_bits=${accumulator_bits}
    Write NPU Words                 ${SCALE_BASE}  ${words}

Run Padded 2x2 Pool
    [Arguments]                     ${ifm_values}  ${mode}  ${expected}  @{extra_commands}
    # IFM 2x2, one channel. Kernel 2x2, stride 1, one padding row and column at the top and left,
    # so the OFM is 2x2 and every window except the last one overlaps the padding.
    Write NPU Values                ${0x2000}  ${ifm_values}
    ${words}=                       Build NPU Commands
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_HEIGHT_M1, 2 - 1)
    ...                             address(Cmd1.SET_OFM_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_IFM_PAD_TOP, 1)
    ...                             cmd0(Cmd0.SET_IFM_PAD_LEFT, 1)
    ...                             @{extra_commands}
    ...                             cmd0(Cmd0.OP_POOL, ${mode})
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${expected}

Run Two-Channel Sum Pool With Scale Stream
    [Arguments]                     ${ofm_precision}  ${expected}
    # IFM 2x2 with two channels in NHWC order: channel 0 is [1 2 / 3 4] (sum 10), channel 1 is
    # [5 6 / 7 8] (sum 26). One 2x2 window, so the OFM is 1x1x2. One record per channel:
    #  oc 0: bias 10,  scale 2^30, shift 31 (x 0.5)
    #  oc 1: bias -18, scale 2^30, shift 32 (x 0.25)
    Write NPU Values                ${0x2000}  ${{[[[1, 5], [2, 6]], [[3, 7], [4, 8]]]}}
    Write Scale Records             ${{[(10, 1 << 30, 31), (-18, 1 << 30, 32)]}}
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_IFM_DEPTH_M1, 2 - 1)
    ...                             address(Cmd1.SET_IFM_STRIDE_X, 2)
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 4)
    ...                             cmd0(Cmd0.SET_OFM_DEPTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_PRECISION, ${ofm_precision})
    ...                             @{SCALE_STREAM}
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.SUM)
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${expected}

Run ArgMax Pool Over Four Elements
    [Arguments]                     ${mode}  ${ifm_width}  ${ifm_height}  ${ifm_values}  ${expected}
    # One channel, one window covering the whole IFM, so the OFM is 1x1x1. The accumulator holds the
    # maximum in its low 16 bits and its kernel position above them (value + 65536 x position).
    # One per-channel record (bias 0, scale 1, shift 16) keeps only the position.
    Write NPU Values                ${0x2000}  ${ifm_values}
    Write Scale Records             ${{[(0, 1, 16)]}}
    ${words}=                       Build NPU Commands
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, ${ifm_width})
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, ${ifm_width} - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, ${ifm_height} - 1)
    ...                             cmd0(Cmd0.SET_OFM_PRECISION, ofm_precision(OfmPrecision.S8))
    ...                             @{SCALE_STREAM}
    ...                             cmd0(Cmd0.OP_POOL, ${mode})
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${expected}

Run 2x Upscaled Sum Pool
    [Arguments]                     ${upscale_mode}  ${expected}
    # IFM [1 2 / 3 4] is stored 2x2 and read 2x2 upscaled as 4x4 (TRM read_ifm halves the
    # coordinates). A 2x2 kernel with stride 1 gives a 3x3 OFM; the IFM is (3 - 1) + 2 = 4 wide.
    Write NPU Values                ${0x2000}  ${{[[1, 2], [3, 4]]}}
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_IFM_UPSCALE, ${upscale_mode})
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 3 - 1)
    ...                             cmd0(Cmd0.SET_OFM_HEIGHT_M1, 3 - 1)
    ...                             address(Cmd1.SET_OFM_STRIDE_Y, 3)
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.SUM)
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${expected}

*** Test Cases ***
Max Pool 2x2 Stride 2 Takes Window Maximum
    Write NPU Values                ${0x2000}  ${{[[1, 3, 2, 0], [4, 2, 1, 5], [0, 6, 7, 1], [2, 1, 8, 3]]}}
    ${words}=                       Build NPU Commands
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 4)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_HEIGHT_M1, 2 - 1)
    ...                             address(Cmd1.SET_OFM_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_STRIDE, 0b11)  # stride_x_lsb and stride_y_lsb: stride 2
    ...                             cmd0(Cmd0.OP_POOL, Pooling.MAX)
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${{[4, 5, 6, 8]}}

Max Pool Padding Uses The Identity Not Zero
    # If padding read as 0, the padded windows would give 0.
    Run Padded 2x2 Pool             ${{[[-5, -3], [-4, -6]]}}  Pooling.MAX  ${{[-5, -3, -4, -3]}}

Min Pool Padding Uses The Identity Not Zero
    # If padding read as 0, the padded windows would give 0.
    Run Padded 2x2 Pool             ${{[[5, 3], [4, 6]]}}  Pooling.MIN  ${{[5, 3, 4, 3]}}

Average Pool Divides By Real Inputs Only
    # The windows hold 1, 2, 2 and 4 real inputs: 4/1, 12/2, 16/2, 40/4.
    Run Padded 2x2 Pool             ${{[[4, 8], [12, 16]]}}  Pooling.AVERAGE  ${{[4, 6, 8, 10]}}

Sum Pool Adds Windows
    # Padding adds nothing.
    Run Padded 2x2 Pool             ${{[[4, 8], [12, 16]]}}  Pooling.SUM  ${{[4, 12, 16, 40]}}

Reduce Sum Adds Across Channels
    # Two positions with four channels each.
    Write NPU Values                ${0x2000}  ${{[[1, 2, 3, 4], [-1, -2, -3, 10]]}}
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_IFM_DEPTH_M1, 4 - 1)
    ...                             address(Cmd1.SET_IFM_STRIDE_X, 4)
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 8)
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.REDUCE_SUM)
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${{[10, 4]}}

Sum Pool Continues From IFM2 Accumulators
    # IFM [1 2 / 3 4] summed by one 2x2 window, starting from the int32 accumulator 100 in IFM2.
    Write NPU Values                ${0x2000}  ${{[[1, 2], [3, 4]]}}
    Write NPU Values                ${0x2100}  ${{[100]}}  element_bytes=4
    ${words}=                       Build NPU Commands
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.SET_IFM2_PRECISION, ifm_precision(IfmPrecision.S32))
    ...                             address(Cmd1.SET_IFM2_STRIDE_X, 4)
    ...                             cmd0(Cmd0.SET_ACC_FORMAT, accumulator_format(accumulator_input=AccumulatorInput.IFM2))  # i32 accumulator
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.SUM)
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${{[110]}}

None Pool Passes IFM2 Accumulators Through
    # Pool mode none reads no IFM: each OFM element is the IFM2 accumulator at the same position,
    # rescaled with the default global identity scale.
    Write NPU Values                ${0x2000}  ${{[1, 2, 3, 4]}}
    Write NPU Values                ${0x2100}  ${{[100, -50, 7, 25]}}  element_bytes=4
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_IFM2_PRECISION, ifm_precision(IfmPrecision.S32))
    ...                             address(Cmd1.SET_IFM2_STRIDE_X, 4)
    ...                             cmd0(Cmd0.SET_ACC_FORMAT, accumulator_format(accumulator_input=AccumulatorInput.IFM2))  # i32 accumulator
    ...                             cmd0(Cmd0.SET_OFM_WIDTH_M1, 4 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.NONE)
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${{[100, -50, 7, 25]}}

ArgMax X Pool Returns The Column Of The First Maximum
    # IFM row [3 9 2 9], kernel 4x1: the maximum 9 is first at x = 1 (9 + 65536 x 1).
    # The tie at x = 3 doesn't replace it, because the TRM compares with a strict >.
    Run ArgMax Pool Over Four Elements  6  4  1  ${{[3, 9, 2, 9]}}  ${{[1]}}

ArgMax Y Pool Returns The Row Of The First Maximum
    # IFM column [5 2 8 8], kernel 1x4: the maximum 8 is first at y = 2 (8 + 65536 x 2).
    # The tie at y = 3 doesn't replace it.
    Run ArgMax Pool Over Four Elements  7  1  4  ${{[5, 2, 8, 8]}}  ${{[2]}}

Sum Pool Reads A 3x1 Tiled IFM
    # IFM column [1 10 100] stored as three one-row tiles (activation_storage = tile3x1):
    # HEIGHT0 = 1 ends tile 0, HEIGHT1 = 2 ends tile 1 (counted from the top), the rest is tile 2.
    # One 1x3 window sums them: 111. Read as 2x2 tiles it gives 101, with HEIGHT1 as tile 1's
    # own height 11, and with no tiling at all 1.
    Write NPU Values                ${0x2000}  ${{[1]}}
    Write NPU Values                ${0x2010}  ${{[10]}}
    Write NPU Values                ${0x2020}  ${{[100]}}
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_IFM_PRECISION, ifm_precision(IfmPrecision.S8) | (1 << 14))  # tile3x1
    ...                             cmd0(Cmd0.SET_IFM_WIDTH0_M1, 1 - 1)
    ...                             cmd0(Cmd0.SET_IFM_HEIGHT0_M1, 1 - 1)
    ...                             cmd0(Cmd0.SET_IFM_HEIGHT1_M1, 2 - 1)
    ...                             address(Cmd1.SET_IFM_BASE1, 0x2010)
    ...                             address(Cmd1.SET_IFM_BASE2, 0x2020)
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 4)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 3 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.SUM)
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${{[111]}}

Per-Channel Scale Stream Scales Each Channel Separately
    # scale_mode = per-channel: oc 0 is (10 + 10) x 0.5 = 10, oc 1 is (26 - 18) x 0.25 = 2.
    # One OFM_SCALE for both channels would give a different oc 1, and without the bias both would differ.
    Run Two-Channel Sum Pool With Scale Stream  ofm_precision(OfmPrecision.S8)  ${{[10, 2]}}

Global Scale Ignores The Scale Stream
    # scale_mode = global: "Global scale (SET_OFM_SCALE), no bias". The identity OFM_SCALE leaves
    # the sums 10 and 26; the records' bias and scale are not used.
    Run Two-Channel Sum Pool With Scale Stream  ofm_precision(OfmPrecision.S8, global_scale=True)  ${{[10, 26]}}

Average Pool Ignores The Scale Stream
    # IFM [4 8 / 12 16], one 2x2 window, per-channel scale mode: 40 / 4 = 10.
    # TRM rescale(): average pooling uses its built-in 1/count, never the record's scale and shift
    # (x 0.5 would give 20).
    Write NPU Values                ${0x2000}  ${{[[4, 8], [12, 16]]}}
    Write Scale Records             ${{[(8, 1 << 30, 31)]}}
    ${words}=                       Build NPU Commands
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 2)
    ...                             cmd0(Cmd0.SET_OFM_PRECISION, ofm_precision(OfmPrecision.S8))
    ...                             @{SCALE_STREAM}
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.AVERAGE)
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${{[10]}}

Per-Channel Scaling Needs A Scale Stream
    # Per-channel scale mode with SCALE_LENGTH = 0, so there is no record for oc 0. The TRM doesn't
    # define reading past the stream; like a failed assert, the model stops with a parse error.
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_OFM_PRECISION, ofm_precision(OfmPrecision.S8))
    ...                             address(Cmd1.SET_SCALE_LENGTH, 0)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.MAX)
    ...                             stop()
    Run Command Stream And Check Parse Error  ${words}  Bias, scale, shift stream decoding aborted

Scale Stream Shorter Than A Channel Set Is Rejected
    # Per-channel scale mode with two OFM channels and a record for each (20 bytes). TRM 3.7.1 and
    # 3.7.3 define the stream as whole channel sets (here 32 records, 320 bytes, unused records zero).
    # The TRM doesn't say what happens when SCALE_LENGTH is shorter; the model rejects the operation.
    Write Scale Records             ${{[(10, 1 << 30, 31), (-18, 1 << 30, 32)]}}
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_IFM_DEPTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_DEPTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_PRECISION, ofm_precision(OfmPrecision.S8))
    ...                             address(Cmd1.SET_SCALE_BASE, ${SCALE_BASE})
    ...                             address(Cmd1.SET_SCALE_LENGTH, 20)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.MAX)
    ...                             stop()
    Run Command Stream And Check Parse Error  ${words}  Bias, scale, shift stream decoding aborted

Average Pool Kernel Above 8x8 Is Rejected
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 9 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.AVERAGE)
    ...                             stop()
    Run Command Stream And Check Parse Error  ${words}  Invalid Average pooling: the kernel exceeds 8x8

Reduce Sum Requires An OFM Depth Of 1
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_IFM_DEPTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_DEPTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.REDUCE_SUM)
    ...                             stop()
    Run Command Stream And Check Parse Error  ${words}  Invalid ReduceSum pooling: the OFM depth must be 1

Pooling Rejects Kernel Dilation
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_KERNEL_STRIDE, 0b1000)  # dilation_x
    ...                             cmd0(Cmd0.OP_POOL, Pooling.MAX)
    ...                             stop()
    Run Command Stream And Check Parse Error  ${words}  Invalid Max pooling: kernel dilation is not allowed

Accumulator Input Requires A 32-Bit IFM2
    # acc_input = ifm2 with the default int8 IFM2.
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_ACC_FORMAT, accumulator_format(accumulator_input=AccumulatorInput.IFM2))
    ...                             cmd0(Cmd0.OP_POOL, Pooling.SUM)
    ...                             stop()
    Run Command Stream And Check Parse Error  ${words}  Accumulator input needs a signed 32-bit IFM2

Nearest Upscale Repeats Each IFM Element
    # mode = nearest: the IFM reads as [1 1 2 2 / 1 1 2 2 / 3 3 4 4 / 3 3 4 4].
    Run 2x Upscaled Sum Pool        Upscale.NEAREST  ${{[4, 6, 8, 8, 10, 12, 12, 14, 16]}}

Zero Upscale Inserts Zeros At Odd Positions
    # mode = zeros: odd x or y reads 0 (TRM read_ifm), so the IFM reads as
    # [1 0 2 0 / 0 0 0 0 / 3 0 4 0 / 0 0 0 0] and every 2x2 window holds exactly one value.
    Run 2x Upscaled Sum Pool        Upscale.INSERT_ZEROS  ${{[1, 2, 2, 3, 4, 4, 3, 4, 4]}}

IFM Upscale Requires A Stride Of 1
    # TRM read_ifm asserts a kernel stride of 1 when the IFM is upscaled.
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_IFM_UPSCALE, Upscale.NEAREST)
    ...                             cmd0(Cmd0.SET_KERNEL_STRIDE, 0b11)  # stride 2
    ...                             cmd0(Cmd0.OP_POOL, Pooling.SUM)
    ...                             stop()
    Run Command Stream And Check Parse Error  ${words}  IFM upscale requires a kernel stride of 1 and a non-chained IFM

Sum Pool With A 48-Bit Accumulator Uses 48-Bit Biases
    # ACC_FORMAT = i48: each record holds a 48-bit bias and a 15-bit scale (TRM 3.7.3).
    #  oc 0: sum 10 + bias -50 x 2^41, scale 1, shift 41: -50. A bias cut to 32 bits gives 0
    #  (its low 32 bits are zero); a bias that isn't sign-extended from bit 47 gives 78.
    #  oc 1: sum 26 + bias -18 = 8, scale 2^14 (the top bit of the 15-bit field), shift 15 (x 0.5): 4.
    Write NPU Values                ${0x2000}  ${{[[[1, 5], [2, 6]], [[3, 7], [4, 8]]]}}
    Write Scale Records             ${{[(-50 << 41, 1, 41), (-18, 1 << 14, 15)]}}  accumulator_bits=48
    Write NPU Values                ${0x2000}  ${{[[[1, 5], [2, 6]], [[3, 7], [4, 8]]]}}
    Write Scale Records             ${{[(-50 << 41, 1, 41), (-18, 1 << 14, 15)]}}  accumulator_bits=48
    ${words}=                       Build NPU Commands
    ...                             cmd0(Cmd0.SET_IFM_DEPTH_M1, 2 - 1)
    ...                             address(Cmd1.SET_IFM_STRIDE_X, 2)
    ...                             address(Cmd1.SET_IFM_STRIDE_Y, 4)
    ...                             cmd0(Cmd0.SET_OFM_DEPTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_OFM_PRECISION, ofm_precision(OfmPrecision.S8))
    ...                             @{SCALE_STREAM}
    ...                             cmd0(Cmd0.SET_ACC_FORMAT, accumulator_format(accumulator=Accumulator.INT48))
    ...                             cmd0(Cmd0.SET_KERNEL_WIDTH_M1, 2 - 1)
    ...                             cmd0(Cmd0.SET_KERNEL_HEIGHT_M1, 2 - 1)
    ...                             cmd0(Cmd0.OP_POOL, Pooling.SUM)
    ...                             stop()
    Submit NPU Words                ${words}
    NPU Status Should Be            ${U85_NPU_STATUS_DONE}
    NPU Int8 Output Should Be       ${{[-50, 4]}}

Global Scale Multiplies And Shifts
    # Global OFM_SCALE 3 with shift 1 (x 1.5): the sums [4 12 16 40] become [6 18 24 60]. Ignoring
    # the shift would give x 3, ignoring the scale x 0.5.
    Run Padded 2x2 Pool             ${{[[4, 8], [12, 16]]}}  Pooling.SUM  ${{[6, 18, 24, 60]}}
    ...                             scale(Cmd1.SET_OFM_SCALE, 3, 1)
