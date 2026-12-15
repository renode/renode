#pragma once

#include <cstdio>
#include <cstdlib>
#include <exception>
#include <memory>
#include <stdexcept>
#include <string>

#include "renode_api.h"

//  Parts shared by the C++ wrappers of the external control API in renode_api.h.
namespace native_host {

//  Thrown when an external control operation fails. The message names the operation and gives Renode's error.
struct operation_failed : std::runtime_error {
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

}  //  namespace native_host
