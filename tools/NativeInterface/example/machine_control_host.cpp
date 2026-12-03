#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <exception>
#include <iterator>
#include <stdexcept>
#include <thread>

#include "native_host.hpp"

using namespace native_host;

//  A host that controls the guest's machine through the external control API.
//  The guest counts its starts in RAM, and on the host's request it writes to the
//  host's device. The scenario named on the command line checks one behavior of
//  the machine functions and reports the result through the exit code.

constexpr const char *machine_name = "machine-control";
constexpr const char *peripheral_name = "sysbus.dut";

constexpr uint64_t start_count_address = 0x40100000;
constexpr uint64_t access_request_address = 0x40100008;
constexpr uint64_t step_milliseconds = 1;
constexpr std::chrono::seconds wait_timeout(10);
constexpr std::chrono::milliseconds poll_interval(1);

//  Thrown when an operation fails, after the operation has reported its error.
struct operation_failed : std::exception { };

//  Thrown when the machine does not behave as a scenario expects.
struct mismatch : std::runtime_error {
    using std::runtime_error::runtime_error;
};

static void require_success(bool succeeded)
{
    if(!succeeded) {
        throw operation_failed();
    }
}

static void expect(bool condition, const char *message)
{
    if(!condition) {
        throw mismatch(message);
    }
}

//  What the reset callback got for the last reset that it reported.
struct reset_report {
    renode_time_t time;
    uint64_t start_count;
};

//  The host's connection to Renode and the handles that the scenarios use.
//  Each operation reports its own errors. The operations that a scenario
//  can't go on without also throw `operation_failed`, which ends the scenario.
class machine_host {
public:
    bool connect(const char *script_path)
    {
        const auto on_read = [](uint64_t, uint8_t *data, uint32_t size) {
            store_little_endian(data, size, 0);
            return true;
        };
        //  Resets the machine during the guest's write, which only the reset-from-access scenario requests.
        //  Returns whether it succeeded, because Renode calls it and an exception can't pass through Renode.
        const auto on_write = [this](uint64_t, const uint8_t *, uint32_t) { return control.reset_machine(); };
        if(!control.connect(script_path, machine_name, peripheral_name, on_read, on_write)) {
            return false;
        }

        bus = control.get_sysbus();
        return bus != nullptr;
    }

    void disconnect()
    {
        control.disconnect();
    }

    void run()
    {
        require_success(control.run_for(step_milliseconds));
    }

    void start()
    {
        require_success(control.start());
    }

    void pause()
    {
        require_success(control.pause());
    }

    void reset()
    {
        require_success(control.reset_machine());
    }

    void register_reset_callback()
    {
        require_success(control.register_machine_reset_callback(this, report_reset));
    }

    int reset_count() const
    {
        return reports;
    }

    reset_report last_reset() const
    {
        return last_report;
    }

    renode_time_t current_time()
    {
        renode_time_t time = 0;
        require_success(control.get_current_time(time));
        return time;
    }

    uint64_t read_quad(uint64_t address)
    {
        uint64_t value = 0;
        require_success(try_read_quad(address, value));
        return value;
    }

    void write_quad(uint64_t address, uint64_t value)
    {
        require_success(check("write the memory", renode_sysbus_write(bus.get(), address, AW_QUAD_WORD, &value, 1)));
    }

private:
    bool try_read_quad(uint64_t address, uint64_t &value)
    {
        return check("read the memory", renode_sysbus_read(bus.get(), address, AW_QUAD_WORD, &value, 1));
    }

    //  Renode calls it during the reset, while the machine is paused, so the
    //  start count that it reads shows whether the guest has started again.
    static void report_reset(void *user_data, renode_time_t *timestamp)
    {
        auto &host = *static_cast<machine_host *>(user_data);
        host.last_report = { *timestamp, 0 };
        //  Reads the count with `try_read_quad`, because an exception can't pass through
        //  Renode. A failed read leaves it at 0, which fails each scenario that checks it.
        host.try_read_quad(start_count_address, host.last_report.start_count);
        //  Counts the report last, because Renode can call this on its own thread,
        //  and a scenario reads the report only after it sees the count change.
        host.reports++;
    }

    external_control control;
    handle<renode_bus_context_t> bus;
    std::atomic<int> reports { 0 };
    reset_report last_report = {};
};

//  Returns whether `condition` became true before the wait timeout.
template <typename Condition> static bool wait_until(Condition condition)
{
    const auto end = std::chrono::steady_clock::now() + wait_timeout;
    while(!condition()) {
        if(std::chrono::steady_clock::now() >= end) {
            return false;
        }
        std::this_thread::sleep_for(poll_interval);
    }
    return true;
}

//  The guest starts again in the run after the host resets the paused machine.
static void check_reset(machine_host &host)
{
    //  Starts the guest once first, so that only a restart can make the start count 2.
    host.run();

    host.reset();
    host.run();

    expect(host.read_quad(start_count_address) == 2, "the guest should have started again after the reset, but it did not");
}

//  The callback reports the host's reset once, when the emulation runs again,
//  with a virtual time inside that run, and before the guest starts again.
static void check_reset_callback(machine_host &host)
{
    host.register_reset_callback();
    //  Starts the guest once first, so that a report with start count 1 shows no restart yet.
    host.run();

    host.reset();
    const int reports_before_run = host.reset_count();
    const renode_time_t run_start = host.current_time();
    host.run();
    const renode_time_t run_end = host.current_time();
    const reset_report report = host.last_reset();

    expect(reports_before_run == 0, "the callback should not have run before the emulation ran again, but it did");
    expect(host.reset_count() == 1, "the callback should have reported the reset once, but it did not");
    expect(run_start < report.time && report.time <= run_end,
           "the callback should have got a virtual time inside the run, but it did not");
    expect(report.start_count == 1, "the guest should not have started again before the callback, but it did");
}

//  The host resets the machine from its own thread while the emulation runs freely.
//  The callback reports the reset once, before the guest starts again.
static void check_reset_while_running(machine_host &host)
{
    host.register_reset_callback();
    host.start();

    expect(wait_until([&host] { return host.read_quad(start_count_address) == 1; }),
           "the guest should have started, but it did not");
    host.reset();
    expect(wait_until([&host] { return host.reset_count() == 1; }),
           "the callback should have reported the reset of the running machine, but it did not");
    expect(wait_until([&host] { return host.read_quad(start_count_address) == 2; }),
           "the guest should have started again after the reset, but it did not");
    host.pause();

    expect(host.reset_count() == 1, "the callback should have reported the reset once, but it did not");
    expect(host.last_reset().start_count == 1, "the guest should not have started again before the callback, but it did");
}

//  The device resets the machine while it serves the guest's write.
static void check_reset_from_access(machine_host &host)
{
    //  Starts the guest once first, so that only a restart can make the start count 2.
    host.run();

    host.write_quad(access_request_address, 1);
    host.run();

    expect(host.read_quad(start_count_address) == 2,
           "the guest should have started again after the reset by the device, but it did not");
}

struct scenario {
    const char *name;
    void (*run)(machine_host &host);
};

constexpr scenario scenarios[] = {
    { "reset",               check_reset               },
    { "reset-callback",      check_reset_callback      },
    { "reset-while-running", check_reset_while_running },
    { "reset-from-access",   check_reset_from_access   },
};

static exit_code run_scenario(const scenario &selected, machine_host &host)
{
    try {
        selected.run(host);
        return exit_pass;
    } catch(const mismatch &error) {
        std::fprintf(stderr, "%s\n", error.what());
        return exit_mismatch;
    } catch(const operation_failed &) {
        return exit_runtime_error;
    }
}

int main(int argc, char *argv[])
{
    const auto named = [argc, argv](const scenario &candidate) { return argc == 3 && std::strcmp(candidate.name, argv[2]) == 0; };
    const auto selected = std::find_if(std::begin(scenarios), std::end(scenarios), named);
    if(selected == std::end(scenarios)) {
        std::fprintf(stderr, "usage: %s <script.resc> <scenario>\n", argv[0]);
        return exit_setup_error;
    }

    machine_host host;
    if(!host.connect(argv[1])) {
        return exit_setup_error;
    }

    const exit_code result = run_scenario(*selected, host);
    host.disconnect();
    return result;
}
