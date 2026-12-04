#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>

#include "native_host.hpp"

using namespace native_host;
using namespace std::chrono_literals;

constexpr const char *machine_name = "custom-commands";
constexpr const char *peripheral_name = "sysbus.dut";

//  Answers each custom command with the reply that `user_data` points to. The reply comes through
//  `user_data` so that the test also fails when the callback doesn't get its user data.
static renode_custom_command_response_data_t *answer(void *user_data, renode_custom_command_event_data_t * /* event */)
{
    const char *reply = static_cast<const char *>(user_data);
    //  `response_string` is a flexible array member, so the allocation adds room for the reply and its null terminator.
    const std::size_t reply_size = std::strlen(reply) + 1;
    auto *response = static_cast<renode_custom_command_response_data_t *>(
        std::malloc(sizeof(renode_custom_command_response_data_t) + reply_size));
    response->command_valid = true;
    std::memcpy(response->response_string, reply, reply_size);
    return response;
}

//  Adds a hook that sends a custom command when the guest starts
//  and writes to the test end register whether the reply is "pong".
constexpr const char *add_hook = R"(sysbus.cpu AddHook 0x40000000 """
_, host = emulationManager.CurrentEmulation.TryGetEmulationElementByName('nativeHost', None)
self.Bus.WriteDoubleWord(0x10000004, int(host.SendCustomCommand('ping') == 'pong'))
""")";

//  `connect` registers a bus access callback first, so the custom command callback gets another
//  event descriptor. Renode then sends a custom command while it runs the guest.
int main(int argc, char *argv[])
{
    char reply[] = "pong";
    std::atomic<uint64_t> result = 0;
    external_control control;
    const auto on_read = [](auto...) { throw mismatch("the guest should not have read the device, but it did"); };
    const auto on_write = [&result](uint64_t address, const uint8_t *data, uint32_t size) {
        expect(address == test_end_address, "the guest should have written only the test end register, but it did not");
        result = load_little_endian(data, size);
    };

    const auto set_up = [&] {
        control.connect(argv[1], machine_name, peripheral_name, on_read, on_write);
        control.register_custom_command_callback(reply, answer);
        control.run_monitor_command(add_hook);
    };
    const auto test = [&] {
        control.run_for(1ms);

        expect(result == test_passed, "the hook should have reported a pass, but it reported " + std::to_string(result.load()));
    };
    return run_test(argc, argv, set_up, test);
}
