/* spklib_serve.h -- the library helper's loop, linked into the iPad build
 * (vendor/spklib/ios/spklib_serve.cpp, built by tools/build_engine_ios.sh).
 *
 * Serves spklib-host's stdio protocol on three file descriptors until the input
 * ends or `host.shutdown` arrives, then closes all three. `err_fd` may be -1.
 * Declared in every build; only the iPad build links and calls it.
 */
#ifndef SPKLIB_SERVE_H
#define SPKLIB_SERVE_H
#ifdef __cplusplus
extern "C" {
#endif

int spklib_serve_fds(int in_fd, int out_fd, int err_fd, const char* store);

#ifdef __cplusplus
}
#endif
#endif /* SPKLIB_SERVE_H */
