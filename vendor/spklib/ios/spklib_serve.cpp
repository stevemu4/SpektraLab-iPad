// spklib_serve.cpp -- spklib-host's stdio loop as a function, for the iPad build.
//
// iPadOS does not let an app start a child process, so the iPad build links spklib
// (MIT, https://github.com/JamesQiu2005/SpektraLab_library, the same commit as
// vendor/spklib/macos/spklib-host) into the app and runs this loop on a thread of its
// own. `HelperProcess` hands it the far ends of the three pipes LibraryHost made, so
// the app speaks exactly the protocol it speaks to the Mac's helper: one JSON request
// per line in, one reply per line out, a "ready" event first.
//
// This is host/main.cpp's serve branch, reading and writing file descriptors instead of
// std::cin and std::cout. It closes all three descriptors when it ends, which is what
// the reader on the app's side sees as the helper exiting.

#include <cstdio>
#include <string>

#include "json.hpp"
#include "spklib/spklib.h"
#include "spklib_serve.h"

using spklib::Json;

namespace {

std::string take(char* s) {
    std::string out = s ? s : "";
    spklib_free(s);
    return out;
}

void say(FILE* out, const Json& j) {
    const std::string line = j.dump(-1, ' ', false, nlohmann::json::error_handler_t::replace) + "\n";
    std::fwrite(line.data(), 1, line.size(), out);
    std::fflush(out);
}

bool read_line(FILE* in, std::string& line) {
    line.clear();
    int c;
    while ((c = std::fgetc(in)) != EOF) {
        if (c == '\n') return true;
        line.push_back(char(c));
    }
    return !line.empty();
}

}  // namespace

extern "C" int spklib_serve_fds(int in_fd, int out_fd, int err_fd, const char* store) {
    FILE* in = in_fd >= 0 ? fdopen(in_fd, "r") : nullptr;
    FILE* out = out_fd >= 0 ? fdopen(out_fd, "w") : nullptr;
    FILE* err = err_fd >= 0 ? fdopen(err_fd, "w") : nullptr;
    auto finish = [&](int rc) {
        if (in) std::fclose(in);
        if (out) std::fclose(out);
        if (err) std::fclose(err);
        return rc;
    };
    if (!in || !out) return finish(2);

    Json options = Json::object();
    if (store && *store) options["store"] = store;
    char* error = nullptr;
    spklib_context* ctx = spklib_create(options.dump().c_str(), &error);
    if (!ctx) {
        const std::string message = take(error);
        if (err) { std::fprintf(err, "spklib (in-app): %s\n", message.c_str()); std::fflush(err); }
        return finish(2);
    }

    say(out, Json{{"event", "ready"}, {"version", spklib_version()}, {"protocol", 1}});
    std::string line;
    while (read_line(in, line)) {
        if (line.empty()) continue;
        Json reply;
        Json id = nullptr;
        try {
            Json req = Json::parse(line);
            id = req.value("id", Json(nullptr));
            const std::string method = req.value("method", std::string());
            if (method == "host.shutdown") {
                say(out, Json{{"id", id}, {"result", {{"shutdown", true}}}});
                break;
            }
            if (method == "host.ping") {
                reply = {{"id", id}, {"result", {{"pong", true}}}};
            } else {
                Json params = req.contains("params") ? req["params"] : Json::object();
                char* body_text = nullptr;
                const int rc = spklib_call(ctx, method.c_str(), params.dump().c_str(), &body_text);
                Json body = Json::parse(take(body_text));
                reply = rc == SPKLIB_OK ? Json{{"id", id}, {"result", body}} : Json{{"id", id}, {"error", body}};
            }
        } catch (const std::exception& e) {
            reply = {{"id", id}, {"error", {{"code", "invalid_params"}, {"message", std::string("bad request: ") + e.what()}, {"data", nullptr}}}};
        }
        say(out, reply);
    }
    spklib_destroy(ctx);
    return finish(0);
}
