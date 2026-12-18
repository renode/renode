This demo showcases connecting to
[WallaBMC](https://github.com/tenstorrent-riscv-software/wallabmc)
emulated on Renode through TAP.

There are two available Renode scripts (`.resc`) files. Both run WallaBMC on a Nucleo F767Zi.

The scripts take care of setting up the TAP interface and connecting
the emulation to it. After loading the script in Renode:

    (monitor) i @complex/wallabmc/nucleo_f767zi_wallabmc.resc

or

    (monitor) i @complex/wallabmc/nucleo_f767zi_wallabmc_with_host.resc

you'll need to assign an IP address on the host end of the TAP. The example WallaBMC
builds are configured to have a default IP address of 192.0.2.55, so assign an IP
on the host from the same subnet, ex.:

    host# ip addr add 192.0.2.1/24 dev tap0

Once you start the emulation, you can connect from your host machine
through telnet or browse the web interface at http://192.0.2.55

The password for the web interface is `demo`, the username is `admin`

## Standalone

The `nucleo_f767zi_wallabmc.resc` script loads a standalone board running just
WallaBMC. This is enough to access the web interface and browse around. Since
this is a standalone build, the power control features will only turn off/on
the builtin green LED of the Nucleo board. Reset blinks the LED.

## With a managed board

The `nucleo_f767zi_wallabmc_with_host.resc` script connects WallaBMC running on
a Nucleo F767ZI to a HiFive Unleashed machine - the host console UART is
connected to WallaBMC, so you can access it through the web dashboard.

HiFive Unleashed has no externally controllable power rails, so host power
control is modeled with a Python-based mock as if the power input was connected
to an external power controller that WallaBMC manages.
