#include <cinttypes>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <mutex>
#include <stdexcept>
#include <string>
#include <tuple>
#include <vector>

#include "test_host.hpp"

using namespace renode_cpp;
using namespace test_host;

//  The host fails every access to the error-triggering register of its device, which makes that
//  access a bus error of the guest's CPU. The guest's exception handler then writes the aborted
//  register of the device, and the host reads the syndrome and the fault address of the abort
//  from the CPU.

constexpr uint64_t device_address = 0x10000000;

struct device_registers {
    uint32_t scratch;
    uint32_t test_end;
    uint32_t trigger_error;
    uint32_t aborted;
};

static_assert(device_address + offsetof(device_registers, test_end) == test_end_address);

enum class exception_class : uint64_t {
    data_abort_same_exception_level = 0x25,
};

enum class fault_status : uint64_t {
    synchronous_external_abort = 0x10,
};

enum class access_direction {
    read,
    write,
};

//  The fields of a Data Abort that show that an access failed and which access it was. The test
//  ignores the instruction syndrome and the other fields, which don't depend on the failure.
struct data_abort {
    exception_class exception;
    fault_status status;
    access_direction direction;
    uint64_t fault_address;

    bool operator==(const data_abort &other) const
    {
        return std::tie(exception, status, direction, fault_address) ==
               std::tie(other.exception, other.status, other.direction, other.fault_address);
    }
};

constexpr data_abort create_external_abort(access_direction direction)
{
    return { exception_class::data_abort_same_exception_level, fault_status::synchronous_external_abort, direction,
             device_address + offsetof(device_registers, trigger_error) };
}

const std::vector<data_abort> expected_aborts = {
    create_external_abort(access_direction::read),
    create_external_abort(access_direction::write),
};

static void fail_trigger_error_access(uint64_t address)
{
    if(address == device_address + offsetof(device_registers, trigger_error)) {
        throw std::runtime_error("the host fails every access to the error-triggering register");
    }
}

static uint64_t read_system_register(external_control &control, const char *name)
{
    using namespace std::string_literals;
    const std::string command = "sysbus.cpu GetSystemRegisterValue \""s + name + "\"";
    const std::string value = control.run_monitor_command(command.c_str());

    return std::stoull(value, /* position */ nullptr, /* base */ 16);
}

static void print_aborts(const char *prefix, const std::vector<data_abort> &aborts)
{
    for(const data_abort &abort : aborts) {
        const uint64_t exception = static_cast<uint64_t>(abort.exception);
        const uint64_t status = static_cast<uint64_t>(abort.status);
        const char *direction = abort.direction == access_direction::write ? "write" : "read";

        std::fprintf(stderr, "%sexception class 0x%" PRIx64 " fault status 0x%" PRIx64 " %s at 0x%" PRIx64 "\n", prefix,
                     exception, status, direction, abort.fault_address);
    }
}

int main(int argc, char *argv[])
{
    const host_arguments arguments = parse_arguments(argc, argv);
    std::mutex mutex;
    std::vector<data_abort> aborts;
    test_result result;
    machine_handle machine;
    external_control *connection = nullptr;

    const auto on_read = [](uint64_t address, uint32_t) -> uint64_t {
        fail_trigger_error_access(address);

        return 0;
    };

    const auto on_write = [&](uint64_t address, uint32_t, uint64_t value) {
        fail_trigger_error_access(address);

        if(address == device_address + offsetof(device_registers, aborted)) {
            const uint64_t syndrome = read_system_register(*connection, "ESR_EL3");
            const data_abort abort = { static_cast<exception_class>(syndrome >> 26 & 0x3f),
                                       static_cast<fault_status>(syndrome & 0x3f),
                                       syndrome >> 6 & 1 ? access_direction::write : access_direction::read,
                                       read_system_register(*connection, "FAR_EL3") };

            std::scoped_lock lock(mutex);
            aborts.push_back(abort);
        } else if(address == device_address + offsetof(device_registers, test_end)) {
            result.report(value);
        }
    };

    const auto set_up = [&](external_control &control) {
        connection = &control;
        machine = control.get_machine("bus-handlers");
        machine.register_access_callback("sysbus.dut", on_read, on_write);

        control.start();
    };

    const auto test = [&](external_control &) {
        result.wait();

        std::scoped_lock lock(mutex);
        if(aborts != expected_aborts) {
            print_aborts("expected: ", expected_aborts);
            print_aborts("  actual: ", aborts);
        }

        expect(aborts == expected_aborts, "the guest should have taken the expected aborts, but it did not");
    };

    return run_test(arguments.script_path, set_up, test);
}
