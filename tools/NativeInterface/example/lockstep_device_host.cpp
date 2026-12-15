#include <chrono>
#include <cstdint>

#include "test_host.hpp"

using namespace renode_cpp;
using namespace test_host;
using namespace std::chrono_literals;

//  A host that runs in lockstep with Renode by calling renode_run_for() on the main thread, while
//  the device serves the guest's accesses on threads of its own. The device serves the guest's
//  write to its start register by writing a word into guest RAM, so it calls Renode during a
//  renode_run_for() call.

constexpr uint64_t start_address = 0x10000008;
constexpr uint64_t data_address = 0x40100000;
constexpr uint32_t data_word = 0xcafe0001;

constexpr const char *machine_name = "lockstep";
constexpr const char *peripheral_name = "sysbus.dut";

struct dut_state {
    sysbus_handle bus;
    test_result result;
};

static void dut_write(dut_state &state, uint64_t address, uint32_t, uint64_t value)
{
    if(address == start_address) {
        state.bus.write(data_address, data_word);
    } else if(address == test_end_address) {
        state.result.report(value);
    }
}

int main(int argc, char *argv[])
{
    const host_arguments arguments = parse_arguments(argc, argv);
    dut_state state;
    machine_handle machine;
    const auto on_read = [](auto...) { return 0; };
    const auto on_write = [&state](auto... access) { dut_write(state, access...); };

    const auto set_up = [&](external_control &control) {
        machine = control.get_machine(machine_name);
        machine.register_access_callback(peripheral_name, on_read, on_write);
        state.bus = machine.get_sysbus();
    };
    const auto test = [&](external_control &control) {
        while(!state.result.reported()) {
            control.run_for(1ms);
        }

        state.result.wait_for_pass();
    };
    return run_test(arguments.script_path, set_up, test);
}
