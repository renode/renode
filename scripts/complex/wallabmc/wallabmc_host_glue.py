# Glue between WallaBMC and managed board

from Antmicro.Renode.Time import TimeInterval

def mc_wallabmc_host_attach(bmc_name, host_name):
    def machine(name):
        ok, m = emulationManager.CurrentEmulation.TryGetMachineByName(name)
        if not ok:
            raise Exception("no machine named '%s'" % name)
        return m

    def halt(mach):
        for cpu in mach.SystemBus.GetCPUs():
            cpu.IsHalted = True
        mach.Reset()

    def boot(mach):
        for cpu in mach.SystemBus.GetCPUs():
            cpu.IsHalted = False

    def synced(fn):
        emulationManager.CurrentEmulation.MasterTimeSource.ExecuteInNearestSyncedState(fn)

    host = machine(host_name)
    halt(host)
    bmc = machine(bmc_name)
    gpiog = bmc["sysbus.gpioPortG"]
    PWR_EN, RST_N = 0, 2
    host_pwr_en = gpiog.Connections[PWR_EN]
    host_rst_n = gpiog.Connections[RST_N]
    host_running = [False]
    
    def hook(_ignored):
        should_boot = host_pwr_en.IsSet and host_rst_n.IsSet
        if should_boot == host_running[0]:
            return

        host_running[0] = should_boot
        if should_boot:
            synced(lambda _timestamp: boot(host))
        else:
            synced(lambda _timestamp: halt(host))

    host_pwr_en.AddStateChangedHook(hook)
    host_rst_n.AddStateChangedHook(hook)
