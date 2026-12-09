#include <algorithm>
#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <mutex>
#include <tuple>
#include <vector>

#include "native_host.hpp"

using namespace native_host;

constexpr const char *machine_name = "bus-handlers";
constexpr const char *peripheral_name = "sysbus.dut";

constexpr uint64_t scratch_address = 0x10000000;

enum class access_type {
    read,
    write,
};

struct bus_access {
    access_type type;
    uint64_t address;
    uint32_t size;
    uint64_t value;

    bool operator==(const bus_access &other) const
    {
        return std::tie(type, address, size, value) == std::tie(other.type, other.address, other.size, other.value);
    }
};

const std::vector<bus_access> expected_accesses = {
    { access_type::write, scratch_address,  sizeof(uint32_t), 0xdeadbeef  },
    { access_type::read,  scratch_address,  sizeof(uint32_t), 0xdeadbeef  },
    { access_type::write, test_end_address, sizeof(uint32_t), test_passed },
};

struct dut_state {
    std::mutex mutex;
    uint64_t scratch = 0;
    std::vector<bus_access> accesses;
    test_result result;
};

static void print_access(FILE *stream, const char *prefix, const bus_access &access)
{
    std::fprintf(stream, "%s%s 0x%08" PRIx64 " size %" PRIu32 " value 0x%" PRIx64 "\n", prefix,
                 access.type == access_type::write ? "write" : "read ", access.address, access.size, access.value);
}

static void record(dut_state &state, const bus_access &entry)
{
    print_access(stdout, "", entry);
    //  The test runner reads stdout through a pipe, which is fully buffered by default.
    //  Flushing sends each access to the pipe as it is recorded, so the trace
    //  survives when the runner kills a hung host.
    std::fflush(stdout);
    state.accesses.push_back(entry);
}

static uint64_t dut_read(dut_state &state, uint64_t address, uint32_t size)
{
    std::scoped_lock lock(state.mutex);

    const uint64_t value = address == scratch_address ? state.scratch : 0;
    record(state, { access_type::read, address, size, value });
    return value;
}

static void dut_write(dut_state &state, uint64_t address, uint32_t size, uint64_t value)
{
    std::scoped_lock lock(state.mutex);

    record(state, { access_type::write, address, size, value });
    if(address == scratch_address) {
        state.scratch = value;
    } else if(address == test_end_address) {
        state.result.report(value);
    }
}

static void print_optional_access(const char *prefix, const std::vector<bus_access> &accesses, size_t index)
{
    if(index < accesses.size()) {
        print_access(stderr, prefix, accesses[index]);
    } else {
        std::fprintf(stderr, "%snone\n", prefix);
    }
}

static void check_accesses(const std::vector<bus_access> &accesses)
{
    bool matched = true;
    const size_t count = std::max(accesses.size(), expected_accesses.size());
    for(size_t i = 0; i < count; i++) {
        if(i < accesses.size() && i < expected_accesses.size() && accesses[i] == expected_accesses[i]) {
            continue;
        }
        matched = false;
        std::fprintf(stderr, "access %u differs\n", static_cast<unsigned>(i));
        print_optional_access("  expected: ", expected_accesses, i);
        print_optional_access("    actual: ", accesses, i);
    }

    expect(matched, "the device should have served the expected accesses, but it did not");
}

int main(int argc, char *argv[])
{
    const host_arguments arguments = parse_arguments(argc, argv);
    dut_state state;
    machine_handle machine;
    //  Declared last, so that it disconnects from Renode, which stops
    //  the callbacks, before the objects that they use are destroyed.
    external_control control;
    const auto on_read = [&state](auto... access) { return dut_read(state, access...); };
    const auto on_write = [&state](auto... access) { dut_write(state, access...); };

    const auto set_up = [&] {
        control.connect(arguments.script_path);
        machine = control.get_machine(machine_name);
        machine.register_access_callback(peripheral_name, on_read, on_write);
        control.start();
    };
    const auto test = [&] {
        //  The accesses include the write of the result, so they also show whether the guest passed.
        state.result.wait();

        std::scoped_lock lock(state.mutex);
        check_accesses(state.accesses);
    };
    return run_test(set_up, test);
}
