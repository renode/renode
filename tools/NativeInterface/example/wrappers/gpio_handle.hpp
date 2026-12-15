#pragma once

#include <cstdint>
#include <functional>
#include <list>
#include <utility>

#include "handle.hpp"

namespace native_host {

//  Gets the new state of a GPIO after it changes.
using gpio_state_handler = std::function<void(bool state)>;

//  A GPIO controller of the machine.
class gpio_handle {
public:
    gpio_handle() = default;
    explicit gpio_handle(handle<renode_gpio_t> gpio)
        : gpio(std::move(gpio))
    {
    }

    void set_state(int32_t index, bool state)
    {
        require_success("set the GPIO state", renode_set_gpio_state(gpio.get(), index, state));
    }

    void register_state_change_callback(int32_t index, gpio_state_handler on_change)
    {
        auto &handler = state_handlers.emplace_back(std::move(on_change));
        require_success("register the GPIO state change callback",
                        renode_register_gpio_state_change_callback(gpio.get(), index, &handler, report_state_change));
    }

private:
    static void report_state_change(void *user_data, renode_gpio_event_data_t *event)
    {
        auto &handler = *static_cast<gpio_state_handler *>(user_data);
        catch_exceptions([&handler, event] { handler(event->state); });
    }

    handle<renode_gpio_t> gpio;
    //  Renode holds a pointer to each handler, and a list keeps the
    //  address of each handler when the list grows or moves.
    std::list<gpio_state_handler> state_handlers;
};

}  //  namespace native_host
