#pragma once

#include <cassert>
#include <cstdint>
#include <functional>
#include <future>
#include <list>
#include <utility>

#include "cpu_handle.hpp"
#include "gpio_handle.hpp"
#include "handle.hpp"
#include "sysbus_handle.hpp"

namespace native_host {

inline uint64_t load_little_endian(const uint8_t *data, uint32_t size)
{
    uint64_t value = 0;
    assert(size <= sizeof(value));
    for(uint32_t i = 0; i < size; i++) {
        value |= static_cast<uint64_t>(data[i]) << (8 * i);
    }
    return value;
}

inline void store_little_endian(uint8_t *data, uint32_t size, uint64_t value)
{
    assert(size <= sizeof(value));
    for(uint32_t i = 0; i < size; i++) {
        data[i] = static_cast<uint8_t>(value >> (8 * i));
    }
}

//  Serves the guest's read of `size` bytes at `address` by returning their value.
//  An exception that it throws makes the access fail.
using read_handler = std::function<uint64_t(uint64_t address, uint32_t size)>;

//  Serves the guest's write of `value`, which is `size` bytes long, to `address`.
//  An exception that it throws makes the access fail.
using write_handler = std::function<void(uint64_t address, uint32_t size, uint64_t value)>;

//  Gets the virtual time of a machine reset.
using machine_reset_handler = std::function<void(renode_time_t time)>;

//  A machine of the emulation. Keep it until the host disconnects from Renode.
//  Renode calls its callbacks until then, and the handles that it gets need it.
class machine_handle {
public:
    machine_handle() = default;
    explicit machine_handle(handle<renode_machine_t> machine)
        : machine(std::move(machine))
    {
    }

    gpio_handle get_gpio(const char *name)
    {
        return gpio_handle(get_handle<renode_gpio_t>("get the GPIO", renode_get_gpio, machine.get(), name));
    }

    cpu_handle get_cpu(const char *name)
    {
        return cpu_handle(get_handle<renode_cpu_t>("get the CPU", renode_get_cpu, machine.get(), name));
    }

    sysbus_handle get_sysbus()
    {
        return sysbus_handle(get_handle<renode_bus_context_t>("get the system bus", renode_get_sysbus, machine.get()));
    }

    void reset()
    {
        require_success("reset the machine", renode_reset_machine(machine.get()));
    }

    void register_reset_callback(machine_reset_handler on_reset)
    {
        auto &handler = reset_handlers.emplace_back(std::move(on_reset));
        require_success("register the machine reset callback",
                        renode_register_machine_reset_callback(machine.get(), &handler, report_reset));
    }

    //  Serves the guest's accesses to the named bus peripheral with the given handlers. Each
    //  access is served on a thread of its own, the way another simulator runs its device models
    //  on threads of its own, while the Renode thread that makes the access waits for it.
    void register_access_callback(const char *peripheral_name, read_handler on_read, write_handler on_write)
    {
        auto peripheral =
            get_handle<renode_bus_peripheral_t>("get the proxy", renode_get_bus_peripheral, machine.get(), peripheral_name);
        auto &served =
            served_peripherals.emplace_back(served_peripheral { std::move(peripheral), std::move(on_read), std::move(on_write) });
        require_success(
            "register the access callback",
            renode_register_sysbus_access_callback(served.peripheral.get(), SYSBUS_CB_BOTH, AW_CB_ANY, &served, serve_access));
    }

private:
    //  A bus peripheral whose accesses the host serves, with the handlers that serve them.
    struct served_peripheral {
        handle<renode_bus_peripheral_t> peripheral;
        read_handler serve_read;
        write_handler serve_write;
    };

    static void serve_access(void *user_data, renode_sysbus_event_data_t *event)
    {
        auto &served = *static_cast<served_peripheral *>(user_data);

        const auto serve = [&served, event] {
            if(event->access_type == SYSBUS_CB_READ) {
                const uint64_t value = served.serve_read(event->address, event->byte_count);
                store_little_endian(event->data, event->byte_count, value);
            } else {
                const uint64_t value = load_little_endian(event->data, event->byte_count);
                served.serve_write(event->address, event->byte_count, value);
            }
        };

        //  `get` waits for the thread and passes on an exception that the handler throws.
        event->access_succeeded = catch_exceptions([&serve] { std::async(std::launch::async, serve).get(); });
    }

    static void report_reset(void *user_data, renode_time_t *time)
    {
        auto &handler = *static_cast<machine_reset_handler *>(user_data);
        catch_exceptions([&handler, time] { handler(*time); });
    }

    handle<renode_machine_t> machine;
    //  Renode holds a pointer to each served peripheral and handler, and a list
    //  keeps the address of each element when the list grows or moves.
    std::list<served_peripheral> served_peripherals;
    std::list<machine_reset_handler> reset_handlers;
};

}  //  namespace native_host
