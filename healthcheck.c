/*
 * healthcheck: exit 0 when llama-server answers GET /health with 200, else 1.
 *
 * The image has no shell, curl or wget, so Docker's HEALTHCHECK needs a program
 * of its own. This one opens a TCP connection to 127.0.0.1:$LLAMA_ARG_PORT
 * (8080 by default), sends one HTTP/1.0 request and reads the status line.
 * Linked statically, no dependencies, gives up after 4 seconds.
 *
 * llama-server answers 503 on /health while the model is loading, so the
 * check turns healthy only when the server can answer a request.
 */
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(void) {
    const char *env = getenv("LLAMA_ARG_PORT");
    long port = env ? strtol(env, NULL, 10) : 8080;
    if (port < 1 || port > 65535) {
        return 1;
    }

    alarm(4);

    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        return 1;
    }
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((unsigned short)port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (connect(fd, (struct sockaddr *)&addr, sizeof addr) != 0) {
        return 1;
    }

    static const char req[] = "GET /health HTTP/1.0\r\nHost: localhost\r\nConnection: close\r\n\r\n";
    if (write(fd, req, sizeof req - 1) != (ssize_t)(sizeof req - 1)) {
        return 1;
    }

    char buf[64];
    size_t got = 0;
    while (got < sizeof buf - 1) {
        ssize_t n = read(fd, buf + got, sizeof buf - 1 - got);
        if (n <= 0) {
            break;
        }
        got += (size_t)n;
        if (memchr(buf, '\n', got)) {
            break;
        }
    }
    buf[got] = '\0';

    /* "HTTP/1.1 200 OK" */
    return (strncmp(buf, "HTTP/1.", 7) == 0 && strncmp(buf + 8, " 200", 4) == 0) ? 0 : 1;
}
