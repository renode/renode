#pragma once

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <exception>
#include <functional>
#include <list>
#include <string>

#include "handle.hpp"
#include "machine_handle.hpp"

namespace native_host {

//  The name of the host's connection among the externals of the emulation.
constexpr const char *connection_name = "nativeHost";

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

}  //  namespace native_host
