#pragma once

#include <cstdint>
#include <type_traits>
#include <utility>

#include "handle.hpp"

namespace native_host {

//  The system bus of the machine. Each access transfers one `T`, an unsigned
//  integer whose size in bytes sets the access width.
class sysbus_handle {
public:
    sysbus_handle() = default;
    explicit sysbus_handle(handle<renode_bus_context_t> bus)
        : bus(std::move(bus))
    {
    }

    template <typename T> T read(uint64_t address)
    {
        T value = 0;
        require_success("read the memory", renode_sysbus_read(bus.get(), address, access_width<T>(), &value, 1));
        return value;
    }

    template <typename T> void write(uint64_t address, T value)
    {
        require_success("write the memory", renode_sysbus_write(bus.get(), address, access_width<T>(), &value, 1));
    }

private:
    template <typename T> static constexpr renode_access_width_t access_width()
    {
        static_assert(std::is_unsigned_v<T> && (sizeof(T) == 1 || sizeof(T) == 2 || sizeof(T) == 4 || sizeof(T) == 8),
                      "an access transfers an unsigned integer of 1, 2, 4 or 8 bytes");
        //  The value of each access width is its size in bytes.
        return static_cast<renode_access_width_t>(sizeof(T));
    }

    handle<renode_bus_context_t> bus;
};

}  //  namespace native_host
