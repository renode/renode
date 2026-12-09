#pragma once

#include <algorithm>
#include <cassert>
#include <chrono>
#include <condition_variable>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <exception>
#include <functional>
#include <future>
#include <iterator>
#include <list>
#include <memory>
#include <mutex>
#include <optional>
#include <stdexcept>
#include <string>
#include <type_traits>
#include <utility>

#include "renode_api.h"

//  Parts shared by the native hosts of the tests in tests/native-interface. Most hosts are one
//  device model that serves the guest's accesses to sysbus.dut through the external control API.
namespace native_host {

//  The guest ends each test by writing its result to this register of the device.
constexpr uint64_t test_end_address = 0x10000004;
constexpr uint64_t test_passed = 1;

//  The name of the host's connection among the externals of the emulation.
constexpr const char *connection_name = "nativeHost";

enum exit_code {
    exit_pass = 0,
    exit_mismatch = 1,
    exit_setup_error = 2,
    exit_runtime_error = 3,
};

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

//  Thrown when an external control operation fails. The message names the operation and gives Renode's error.
struct operation_failed : std::runtime_error {
    using std::runtime_error::runtime_error;
};

//  Thrown when the emulation does not behave as the host expects.
struct mismatch : std::runtime_error {
    using std::runtime_error::runtime_error;
};

//  Throws `operation_failed` with the error of the operation when the operation failed.
inline void require_success(const char *operation, renode_error_t *error)
{
    if(error == NO_ERROR) {
        return;
    }

    using namespace std::string_literals;
    const std::string message = "failed to "s + operation + ": " + (error->message ? error->message : "<no message>");
    renode_free_error(error);
    throw operation_failed(message);
}

inline void expect(bool condition, const std::string &message)
{
    if(!condition) {
        throw mismatch(message);
    }
}

//  Runs `function` and returns true, or prints its exception and returns false.
//  Callbacks from Renode use it, because an exception can't pass through Renode.
template <typename Function> bool catch_exceptions(Function function) noexcept
{
    try {
        function();
        return true;
    } catch(const std::exception &error) {
        std::fprintf(stderr, "%s\n", error.what());
        return false;
    }
}

struct free_handle {
    void operator()(void *handle) const
    {
        std::free(handle);
    }
};

//  A handle that the external control library allocates with malloc.
template <typename T> using handle = std::unique_ptr<T, free_handle>;

//  Calls an external control function that returns a new handle through its last parameter.
template <typename T, typename Function, typename... Arguments>
handle<T> get_handle(const char *operation, Function function, Arguments... arguments)
{
    T *result = nullptr;
    require_success(operation, function(arguments..., &result));
    return handle<T>(result);
}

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

//  Returns the reply to a custom command. An exception that
//  it throws makes Renode get an error instead of a reply.
using custom_command_handler = std::function<std::string(const char *command)>;

//  The external control handles that a host holds until it quits.
//  Each operation throws `operation_failed` when it fails.
class external_control {
public:
    external_control() = default;
    //  The destructor disconnects from Renode, so the object can't be copied.
    external_control(const external_control &) = delete;
    external_control &operator=(const external_control &) = delete;

    //  Disconnects from Renode, which ends it.
    ~external_control()
    {
        if(renode == nullptr) {
            return;
        }

        //  Reports a failure itself, because a destructor can't throw.
        try {
            require_success("disconnect from Renode", renode_disconnect(&renode));
        } catch(const std::exception &error) {
            std::fprintf(stderr, "%s\n", error.what());
        }
    }

    //  Starts Renode in this process, connects to it and runs the script, which creates the machines.
    void connect(const char *script_path)
    {
        renode_in_process_options_t options = {};
        options.serialize_requests = true;
        require_success("connect to Renode", renode_connect_in_process(connection_name, &options, &renode));
        require_success("run the script", renode_run_script(renode, script_path));
    }

    machine_handle get_machine(const char *name)
    {
        return machine_handle(get_handle<renode_machine_t>("get the machine", renode_get_machine, renode, name));
    }

    //  Starts the emulation, which then runs freely until the host pauses it or quits.
    void start()
    {
        require_success("start the emulation", renode_start(renode));
    }

    void pause()
    {
        require_success("pause the emulation", renode_pause(renode));
    }

    //  Sets the virtual time between the synchronization points of the emulation.
    void set_quantum(std::chrono::nanoseconds quantum)
    {
        renode_time_t time;
        require_success("create the quantum", renode_create_time(quantum.count(), TU_NANOSECONDS, &time));
        require_success("set the quantum", renode_set_quantum(renode, time));
    }

    //  Runs the emulation for `duration` of virtual time and returns when the time has passed.
    void run_for(std::chrono::nanoseconds duration)
    {
        renode_time_t time;
        require_success("create the run time", renode_create_time(duration.count(), TU_NANOSECONDS, &time));
        require_success("run the emulation", renode_run_for(renode, time));
    }

    renode_time_t get_current_time()
    {
        renode_time_t time;
        require_success("get the current time", renode_get_current_time(renode, &time));
        return time;
    }

    void register_custom_command_callback(custom_command_handler answer)
    {
        auto &handler = custom_command_handlers.emplace_back(std::move(answer));
        require_success("register the custom command callback",
                        renode_register_custom_command_callback(renode, &handler, answer_custom_command));
    }

    //  Runs a Monitor command through the connection and returns its output.
    std::string run_monitor_command(const char *command)
    {
        char *output = nullptr;
        require_success("run a Monitor command", renode_run_monitor_command(renode, command, &output));

        const std::string result = output;
        std::free(output);
        return result;
    }

private:
    static renode_custom_command_response_data_t *answer_custom_command(void *user_data,
                                                                        renode_custom_command_event_data_t *event)
    {
        auto &handler = *static_cast<custom_command_handler *>(user_data);
        std::string reply;
        if(!catch_exceptions([&handler, &reply, event] { reply = handler(event->command); })) {
            //  The library answers Renode with an error when it gets no response.
            return nullptr;
        }

        //  The library frees the response. `response_string` is a flexible array member, so
        //  the allocation adds room for the reply and its null terminator.
        auto *response = static_cast<renode_custom_command_response_data_t *>(
            std::malloc(sizeof(renode_custom_command_response_data_t) + reply.size() + 1));
        response->command_valid = true;
        std::memcpy(response->response_string, reply.c_str(), reply.size() + 1);
        return response;
    }

    renode_t *renode = nullptr;
    //  Renode holds a pointer to each handler, and a list keeps the
    //  address of each handler when the list grows.
    std::list<custom_command_handler> custom_command_handlers;
};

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

}  //  namespace native_host
