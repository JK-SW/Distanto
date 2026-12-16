#ifndef DISTANTO_CCURL_H
#define DISTANTO_CCURL_H

// Linux: one HTTP request with libcurl (its variadic options cannot be set from Swift).
#include <curl/curl.h>
#include <stddef.h>

typedef struct {
    const char *url;
    int head;             // HEAD instead of GET
    int follow_redirects; // an https address is redirected to https only
    long timeout_ms;      // of the whole request
    int (*cancelled)(void *context);
    void *context;
} distanto_request;

/// Makes the request on a new connection; nothing (connections, TLS sessions, certification
/// authorities) is kept for the next one. The body is written to `body`: more than `capacity` bytes
/// fails with CURLE_WRITE_ERROR. `status` is the HTTP status, `length` the bytes written.
CURLcode distanto_fetch(const distanto_request *request, unsigned char *body, size_t capacity, size_t *length,
                        long *status);

#endif
