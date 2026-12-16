#include "ccurl.h"

#include <pthread.h>
#include <string.h>

static pthread_once_t initialized = PTHREAD_ONCE_INIT;

static void initialize(void) {
    curl_global_init(CURL_GLOBAL_DEFAULT);
}

struct body {
    unsigned char *data;
    size_t capacity;
    size_t length;
};

static size_t collect(char *data, size_t size, size_t count, void *context) {
    struct body *body = context;
    size_t added = size * count;
    if (added > body->capacity - body->length) {
        return 0; // too much: curl stops with CURLE_WRITE_ERROR
    }
    if (added > 0) {
        memcpy(body->data + body->length, data, added);
        body->length += added;
    }
    return added;
}

static int progress(void *context, curl_off_t dltotal, curl_off_t dlnow, curl_off_t ultotal, curl_off_t ulnow) {
    (void)dltotal;
    (void)dlnow;
    (void)ultotal;
    (void)ulnow;
    const distanto_request *request = context;
    return request->cancelled(request->context);
}

CURLcode distanto_fetch(const distanto_request *request, unsigned char *data, size_t capacity, size_t *length,
                        long *status) {
    *length = 0;
    *status = 0;
    pthread_once(&initialized, initialize);
    CURL *curl = curl_easy_init();
    if (curl == NULL) {
        return CURLE_FAILED_INIT;
    }
    struct body body = {data, capacity, 0};
    int https = strncmp(request->url, "https:", 6) == 0;
    // The address and the protocols allowed (an https address is never redirected to http): a
    // libcurl that refuses them does not make the request.
    if (curl_easy_setopt(curl, CURLOPT_URL, request->url) != CURLE_OK ||
        curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http,https") != CURLE_OK ||
        curl_easy_setopt(curl, CURLOPT_REDIR_PROTOCOLS_STR, https ? "https" : "http,https") != CURLE_OK) {
        curl_easy_cleanup(curl);
        return CURLE_FAILED_INIT;
    }
    curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, request->follow_redirects ? 1L : 0L);
    curl_easy_setopt(curl, CURLOPT_MAXREDIRS, 10L);
    curl_easy_setopt(curl, CURLOPT_NOBODY, request->head ? 1L : 0L);
    curl_easy_setopt(curl, CURLOPT_USERAGENT, "Distanto");
    curl_easy_setopt(curl, CURLOPT_TIMEOUT_MS, request->timeout_ms);
    // Threads: no signals; a name lookup still running at the timeout is not waited for.
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(curl, CURLOPT_QUICK_EXIT, 1L);
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, collect);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &body);
    curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);
    curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, progress);
    curl_easy_setopt(curl, CURLOPT_XFERINFODATA, (void *)request);
    CURLcode code = curl_easy_perform(curl);
    *length = body.length;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, status);
    curl_easy_cleanup(curl);
    return code;
}
