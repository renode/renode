#include <atomic>
#include <chrono>
#include <string>

#include "native_host.hpp"

using namespace native_host;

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

static void on_gpio_output_change(void *user_data, renode_gpio_event_data_t *event)
{
    static_cast<std::atomic<bool> *>(user_data)->store(event->state);
}

int main(int argc, char *argv[])
{
    std::atomic<bool> output_state = false;
    external_control control;
    handle<renode_gpio_t> gpio;

    const auto set_up = [&] {
        control.connect(argv[1], machine_name);
        control.set_quantum(step_duration);
        gpio = control.get_gpio(gpio_peripheral_name);
        require_success("register the GPIO output callback", renode_register_gpio_state_change_callback(
                                                                 gpio.get(), gpio_output, &output_state, on_gpio_output_change));
    };
    const auto test = [&] {
        for(int step = 0; step < step_count; step++) {
            //  The input toggles in every step, so that every step changes the output. A state
            //  change callback that arrived a step late would leave the previous state, which the
            //  check catches.
            const bool input_state = step % 2 == 0;
            require_success("set the GPIO input", renode_set_gpio_state(gpio.get(), gpio_input, input_state));

            control.run_for(step_duration);

            expect(output_state == input_state,
                   "the GPIO output should have followed the input in step " + std::to_string(step) + ", but it did not");
        }
    };
    return run_test(argc, argv, set_up, test);
}
