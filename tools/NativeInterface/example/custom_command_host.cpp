#include <atomic>
#include <chrono>
#include <cstdint>
#include <string>

#include "native_host.hpp"

using namespace native_host;
using namespace std::chrono_literals;

constexpr const char *machine_name = "custom-commands";
constexpr const char *peripheral_name = "sysbus.dut";

//  Adds a hook that sends a custom command when the guest starts
//  and writes to the test end register whether the reply is "pong".
constexpr const char *add_hook = R"(sysbus.cpu AddHook 0x40000000 """
_, host = emulationManager.CurrentEmulation.TryGetEmulationElementByName('nativeHost', None)
self.Bus.WriteDoubleWord(0x10000004, int(host.SendCustomCommand('ping') == 'pong'))
""")";

//  The host registers a bus access callback first, so the custom command callback gets another
//  event descriptor. Renode then sends a custom command while it runs the guest.
int main(int argc, char *argv[])
{
    const host_arguments arguments = parse_arguments(argc, argv);
    std::atomic<uint64_t> result = 0;
    machine_handle machine;
    //  Declared last, so that it disconnects from Renode, which stops
    //  the callbacks, before the objects that they use are destroyed.
    external_control control;
    const auto on_read = [](auto...) -> uint64_t { throw mismatch("the guest should not have read the device, but it did"); };
    const auto on_write = [&result](uint64_t address, uint32_t, uint64_t value) {
        expect(address == test_end_address, "the guest should have written only the test end register, but it did not");
        result = value;
    };

    const auto set_up = [&] {
        control.connect(arguments.script_path);
        machine = control.get_machine(machine_name);
        machine.register_access_callback(peripheral_name, on_read, on_write);
        control.register_custom_command_callback([](const char *) { return "pong"; });
        control.run_monitor_command(add_hook);
    };
    const auto test = [&] {
        control.run_for(1ms);

        expect(result == test_passed, "the hook should have reported a pass, but it reported " + std::to_string(result.load()));
    };
    return run_test(set_up, test);
}
