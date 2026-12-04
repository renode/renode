#include <functional>
#include <future>
#include <string>

#include "native_host.hpp"

using namespace native_host;

constexpr const char *machine_name = "custom-commands";
constexpr int repeats = 500;

//  Writes `value` to `address` with a Monitor command, then reads it
//  back `repeats` times and returns how many outputs lack `value`.
static int count_wrong_outputs(external_control &control, const char *address, const char *value)
{
    const std::string write_command = std::string("sysbus WriteDoubleWord ") + address + " " + value;
    const std::string read_command = std::string("sysbus ReadDoubleWord ") + address;
    int wrong = 0;

    control.run_monitor_command(write_command.c_str());

    for(int repeat = 0; repeat < repeats; repeat++) {
        if(control.run_monitor_command(read_command.c_str()).find(value) == std::string::npos) {
            wrong++;
        }
    }

    return wrong;
}

//  Runs Monitor commands from two threads through one connection at
//  the same time and checks that each thread gets its own output.
int main(int argc, char *argv[])
{
    external_control control;
    const auto set_up = [&] { control.connect(argv[1], machine_name); };
    const auto test = [&] {
        //  `get` waits for the other thread and passes on an exception that it throws.
        auto other = std::async(std::launch::async, count_wrong_outputs, std::ref(control), "0x40100004", "0x22222222");
        const int wrong = count_wrong_outputs(control, "0x40100000", "0x11111111");
        const int other_wrong = other.get();

        expect(wrong == 0 && other_wrong == 0, "each thread should have got " + std::to_string(repeats) +
                                                   " correct outputs, but " + std::to_string(wrong) + " and " +
                                                   std::to_string(other_wrong) + " were wrong");
    };
    return run_test(argc, argv, set_up, test);
}
