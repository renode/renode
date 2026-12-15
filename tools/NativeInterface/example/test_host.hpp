#pragma once

#include <algorithm>
#include <condition_variable>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iterator>
#include <mutex>
#include <optional>
#include <stdexcept>
#include <string>

#include "wrappers/external_control.hpp"

//  Parts shared by the native hosts of the tests in tests/native-interface. Most hosts are one
//  device model that serves the guest's accesses to sysbus.dut through the external control API.
namespace test_host {

using namespace renode_cpp;

//  The guest ends each test by writing its result to this register of the device.
constexpr uint64_t test_end_address = 0x10000004;
constexpr uint64_t test_passed = 1;

enum exit_code {
    exit_pass = 0,
    exit_mismatch = 1,
    exit_setup_error = 2,
    exit_runtime_error = 3,
};

//  Thrown when the emulation does not behave as the host expects.
struct mismatch : std::runtime_error {
    using std::runtime_error::runtime_error;
};

inline void expect(bool condition, const std::string &message)
{
    if(!condition) {
        throw mismatch(message);
    }
}

//  The result that the guest writes to the test end register. The device's write handler
//  reports it, and the test waits for it or checks whether it has come.
class test_result {
public:
    void report(uint64_t value)
    {
        std::scoped_lock lock(mutex);
        result = value;
        result_reported.notify_all();
    }

    bool reported()
    {
        std::scoped_lock lock(mutex);
        return result.has_value();
    }

    //  Waits until the guest reports its result and returns it.
    uint64_t wait()
    {
        std::unique_lock lock(mutex);
        result_reported.wait(lock, [this] { return result.has_value(); });
        return *result;
    }

    //  Waits until the guest reports its result and expects a pass.
    void wait_for_pass()
    {
        const uint64_t value = wait();
        expect(value == test_passed, "the guest should have reported a pass, but it reported " + std::to_string(value));
    }

private:
    std::mutex mutex;
    std::condition_variable result_reported;
    std::optional<uint64_t> result;
};

struct host_arguments {
    const char *script_path;
    //  The scenario to run, or null when the command line names none.
    const char *scenario_name;
};

inline host_arguments parse_arguments(int argc, char *argv[])
{
    if(argc != 2 && argc != 3) {
        std::fprintf(stderr, "usage: %s <script.resc> [<scenario>]\n", argv[0]);
        std::exit(exit_setup_error);
    }

    return { argv[1], argc == 3 ? argv[2] : nullptr };
}

//  Connects to Renode with the script and runs a host's test. `set_up` gets the handles that `test` uses,
//  and `test` runs the emulation and checks its behavior. Returns the test's exit code. It disconnects
//  before it returns, so the caller's objects that the callbacks use outlive the connection.
template <typename SetUp, typename Test> exit_code run_test(const char *script_path, SetUp set_up, Test test)
{
    external_control control;
    try {
        control.connect(script_path);
        set_up(control);
    } catch(const operation_failed &error) {
        std::fprintf(stderr, "setup error: %s\n", error.what());
        return exit_setup_error;
    }

    try {
        test(control);
        return exit_pass;
    } catch(const mismatch &error) {
        std::fprintf(stderr, "mismatch: %s\n", error.what());
        return exit_mismatch;
    } catch(const operation_failed &error) {
        std::fprintf(stderr, "runtime error: %s\n", error.what());
        return exit_runtime_error;
    }
}

template <typename Host> struct scenario {
    const char *name;
    void (*run)(Host &host, external_control &control);
};

//  Sets up a `Host` with the script, then runs the scenario with
//  the given name. Returns the exit code for `main`.
template <typename Host, std::size_t count>
exit_code run_named_scenario(const char *script_path, const char *scenario_name, const scenario<Host> (&scenarios)[count])
{
    if(scenario_name == nullptr) {
        std::fprintf(stderr, "the command line should name a scenario, but it names none\n");
        return exit_setup_error;
    }

    const auto named = [scenario_name](const scenario<Host> &candidate) {
        return std::strcmp(candidate.name, scenario_name) == 0;
    };
    const auto selected = std::find_if(std::begin(scenarios), std::end(scenarios), named);
    if(selected == std::end(scenarios)) {
        std::fprintf(stderr, "the host has no scenario named %s\n", scenario_name);
        return exit_setup_error;
    }

    Host host;
    const auto set_up = [&host](external_control &control) { host.set_up(control); };
    const auto run = [&host, selected](external_control &control) { selected->run(host, control); };
    return run_test(script_path, set_up, run);
}

}  //  namespace test_host
