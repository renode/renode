if request.IsInit:
    mux_selectors = [0] * 32
    register_stubs = {
        # SYSTICKCLKSEL1
        0x264: 0x3, 
        # FRGCTRL[0] / FLEXFRG0CTRL
        0x320: 0xFF, 
        # FROHFDIV / FROHFCLKDIV
        0x388: 0x0,
        # FRGCTRL / FRO1MCLKDIV
        0x3A0: 0xFF, 
        # WDTOSCCTRL
        0x508: 0x0, 
        # PLL1NDEC
        0x568: 0x0, 
        # FLEXCOMMCLKDIV[0]
        0x850: 0x0, 
        # CLOCK_CTRL
        0xA18: 0xFF
    }

if 0x280 <= request.Offset < 0x300:
    sel = (request.Offset - 0x280) // 4
    if request.IsWrite:
        mux_selectors[sel] = request.Value
    else:
        request.Value = mux_selectors[sel]
else:
    request.Value = register_stubs.get(request.Offset, (0x0 if (request.Counter % 2) else 0xFFFFFFFF))
