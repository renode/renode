#pragma once

#include <cstdint>
#include <utility>

#include "handle.hpp"

namespace native_host {

//  A CPU of the machine.
class cpu_handle {
public:
    cpu_handle() = default;
    explicit cpu_handle(handle<renode_cpu_t> cpu)
        : cpu(std::move(cpu))
    {
    }

    uint64_t get_pc()
    {
        uint64_t pc = 0;
        require_success("get the PC", renode_get_cpu_pc(cpu.get(), &pc));
        return pc;
    }

    void set_pc(uint64_t pc)
    {
        require_success("set the PC", renode_set_cpu_pc(cpu.get(), pc));
    }

    bool is_halted()
    {
        bool halted = false;
        require_success("get the halted state", renode_is_cpu_halted(cpu.get(), &halted));
        return halted;
    }

    void set_halted(bool halted)
    {
        require_success("set the halted state", renode_set_cpu_halted(cpu.get(), halted));
    }

private:
    handle<renode_cpu_t> cpu;
};

}  //  namespace native_host
