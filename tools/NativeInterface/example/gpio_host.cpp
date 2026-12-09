#include <atomic>
#include <cstdint>

#include "native_host.hpp"

using namespace native_host;

//  The device serves the guest's write to its start register by writing a word into guest RAM and
//  then pulsing the GPIO input high and back to low, so that the GPIO controller latches an
//  interrupt for the data. The device also watches a GPIO output that the guest drives, and its
//  output state register returns the last state that the state change callback reported. Each
//  change takes effect at the next synchronization point, so the guest waits for each change and
//  reports when it has seen all of them.

constexpr uint64_t start_address = 0x10000008;
constexpr uint64_t output_state_address = 0x10000010;
constexpr uint64_t data_address = 0x40100000;
constexpr uint32_t data_word = 0xcafe0001;

constexpr const char *machine_name = "bus-handlers";
constexpr const char *peripheral_name = "sysbus.dut";
constexpr const char *gpio_peripheral_name = "sysbus.gpio";
constexpr int gpio_input = 0;
constexpr int gpio_output = 1;

struct dut_state {
    std::atomic<bool> output_state = false;
    gpio_handle gpio;
    sysbus_handle bus;
    test_result result;
};

static uint64_t dut_read(dut_state &state, uint64_t address, uint32_t)
{
    return address == output_state_address ? state.output_state.load() : 0;
}

static void dut_write(dut_state &state, uint64_t address, uint32_t, uint64_t value)
{
    if(address == start_address) {
        state.bus.write(data_address, data_word);
        state.gpio.set_state(gpio_input, true);
        state.gpio.set_state(gpio_input, false);
    } else if(address == test_end_address) {
        state.result.report(value);
    }
}

int main(int argc, char *argv[])
{
    const host_arguments arguments = parse_arguments(argc, argv);
    dut_state state;
    machine_handle machine;
    //  Declared last, so that it disconnects from Renode, which stops
    //  the callbacks, before the objects that they use are destroyed.
    external_control control;
    const auto on_read = [&state](auto... access) { return dut_read(state, access...); };
    const auto on_write = [&state](auto... access) { dut_write(state, access...); };

    const auto set_up = [&] {
        control.connect(arguments.script_path);
        machine = control.get_machine(machine_name);
        machine.register_access_callback(peripheral_name, on_read, on_write);
        state.gpio = machine.get_gpio(gpio_peripheral_name);
        state.bus = machine.get_sysbus();
        state.gpio.register_state_change_callback(gpio_output,
                                                  [&state](bool output_state) { state.output_state = output_state; });
        control.start();
    };
    const auto test = [&] { state.result.wait_for_pass(); };
    return run_test(set_up, test);
}
