#include <atomic>
#include <chrono>
#include <string>

#include "test_host.hpp"

using namespace renode_cpp;
using namespace test_host;

//  A host that runs in lockstep with Renode, the way a simulator on one thread advances its own
//  simulation and Renode in turn. The guest CPU keeps copying the GPIO input to the GPIO output.
//  One step:
//
//                    paused                one quantum                  paused
//                 |<-------->|<------------------------------------>|<----------->|
//  host           set input  renode_run_for() .....................   returns, checks the output
//  GPIO input     __/--------------------------------------------------------------
//  GPIO output    ___________________/---------------------------------------------
//  output event                      |- waits for the sync point -->* callback
//  virtual time              --------------------------------------->
//  real time      ---------------------------------------------------------------->

constexpr const char *machine_name = "lockstep";
constexpr const char *gpio_peripheral_name = "sysbus.gpio";
constexpr int gpio_input = 0;
constexpr int gpio_output = 1;
constexpr int step_count = 100;

//  Each step is one quantum, so that the end of the step is the only synchronization point in it.
constexpr std::chrono::milliseconds step_duration(1);

int main(int argc, char *argv[])
{
    const host_arguments arguments = parse_arguments(argc, argv);
    std::atomic<bool> output_state = false;
    machine_handle machine;
    gpio_handle gpio;

    const auto set_up = [&](external_control &control) {
        control.set_quantum(step_duration);
        machine = control.get_machine(machine_name);
        gpio = machine.get_gpio(gpio_peripheral_name);
        gpio.register_state_change_callback(gpio_output, [&output_state](bool state) { output_state = state; });
    };
    const auto test = [&](external_control &control) {
        for(int step = 0; step < step_count; step++) {
            //  The input toggles in every step, so that every step changes the output. A state
            //  change callback that arrived a step late would leave the previous state, which the
            //  check catches.
            const bool input_state = step % 2 == 0;
            gpio.set_state(gpio_input, input_state);

            control.run_for(step_duration);

            expect(output_state == input_state,
                   "the GPIO output should have followed the input in step " + std::to_string(step) + ", but it did not");
        }
    };
    return run_test(arguments.script_path, set_up, test);
}
