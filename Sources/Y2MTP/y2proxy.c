/* Runs libmtp in a helper process and talks to it over two pipes.
 * Frame: 1 byte kind, 4 bytes length, payload. Both ends are the same program,
 * so numbers go in native byte order. */
#include "y2real.h"
#include <errno.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

/* Longest silence before the helper is taken for dead. The worst stall seen on a
 * healthy link is 2 s. Killing it is safe: every call can be retried. */
#define QUIET_MS 25000

enum { OP_OPEN = 1, OP_LIST, OP_WALK, OP_READ, OP_DOWNLOAD, OP_PUT, OP_REPLACE, OP_FINISH, OP_DELETE, OP_RMDIR };
enum { F_CALL = 'C', F_ITEM = 'I', F_PROGRESS = 'P', F_RESULT = 'R' };

typedef struct { uint32_t op, flag1, flag2, len; uint64_t n; char s1[2048], s2[2048], s3[1024]; } call_t;
typedef struct { uint32_t id; int32_t folder; uint64_t size; int64_t mtime; char name[2048]; } item_t;
typedef struct { uint64_t done, total; } prog_t;
typedef struct { int32_t rc; uint32_t got; char err[1024]; y2_info info; } result_t;

static int write_all(int fd, const void *p, size_t n) {
    const char *c = p;
    while (n) { ssize_t k = write(fd, c, n); if (k < 0 && errno == EINTR) continue; if (k <= 0) return -1; c += k; n -= (size_t)k; }
    return 0;
}
static int read_all(int fd, void *p, size_t n, int timeout) {
    char *c = p;
    while (n) {
        struct pollfd f = { fd, POLLIN, 0 };
        int r = poll(&f, 1, timeout);
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0) return -1;
        ssize_t k = read(fd, c, n);
        if (k < 0 && errno == EINTR) continue;
        if (k <= 0) return -1;
        c += k; n -= (size_t)k;
    }
    return 0;
}
static int send_frame(int fd, char kind, const void *p, uint32_t len) {
    char h[5]; h[0] = kind; memcpy(h + 1, &len, 4);
    return write_all(fd, h, 5) || write_all(fd, p, len);
}

/* ---- helper side ---- */

static int out_fd = -1;
static void on_progress(uint64_t done, uint64_t total, void *c) { (void)c; prog_t p = { done, total }; send_frame(out_fd, F_PROGRESS, &p, sizeof p); }
static void on_walk(uint32_t id, const char *path, uint64_t size, int64_t mtime, void *c) {
    (void)c; item_t i = { .id = id, .size = size, .mtime = mtime };
    strlcpy(i.name, path, sizeof i.name); send_frame(out_fd, F_ITEM, &i, sizeof i);
}
static void on_list(const char *name, int folder, uint64_t size, void *c) {
    (void)c; item_t i = { .folder = folder, .size = size };
    strlcpy(i.name, name, sizeof i.name); send_frame(out_fd, F_ITEM, &i, sizeof i);
}

int y2_helper_main(void) {
    signal(SIGPIPE, SIG_IGN); /* if the app dies mid-song, still finish that song */
    signal(SIGINT, SIG_IGN);
    out_fd = dup(1); dup2(2, 1); /* libmtp prints to stdout */
    unsigned char *buf = malloc(8u << 20);
    char h[5]; call_t c;
    while (!read_all(0, h, 5, -1)) {
        uint32_t len; memcpy(&len, h + 1, 4);
        if (h[0] != F_CALL || len != sizeof c || read_all(0, &c, sizeof c, -1)) break;
        result_t r; memset(&r, 0, sizeof r);
        switch (c.op) {
        case OP_OPEN: r.rc = real_open(&r.info); break;
        case OP_LIST: r.rc = real_list(c.s1, on_list, NULL); break;
        case OP_WALK: r.rc = real_walk(c.s1, on_walk, NULL); break;
        case OP_READ: r.rc = c.len > (8u << 20) ? Y2_LOCAL_IO : real_read(c.flag1, c.n, c.len, buf, &r.got); break;
        case OP_DOWNLOAD: r.rc = real_download(c.s1, c.n, c.s2, on_progress, NULL); break;
        case OP_PUT: r.rc = real_put(c.s1, c.s2, c.s3, (int)c.flag1, (int)c.flag2, on_progress, NULL); break;
        case OP_REPLACE: r.rc = real_replace(c.s1, c.s2, c.n, (int)c.flag2, on_progress, NULL); break;
        case OP_FINISH: r.rc = real_finish_swap(c.s1); break;
        case OP_DELETE: r.rc = real_delete(c.s1, c.n); break;
        case OP_RMDIR: r.rc = real_delete_empty_folder(c.s1); break;
        default: r.rc = Y2_NOT_OPEN;
        }
        if (r.rc) strlcpy(r.err, real_error(), sizeof r.err);
        if (send_frame(out_fd, F_RESULT, &r, sizeof r) || (r.got && write_all(out_fd, buf, r.got))) break;
        if (r.rc == Y2_LINK_LOST) _exit(1); /* do not let libmtp clean up a dead link: that is where it crashes */
    }
    real_close();
    return 0;
}

/* ---- app side ---- */

static pid_t child = 0;
static int to = -1, from = -1;
static char perr[1024];
const char *y2_last_error(void) { return perr; }

static void drop(int nicely) {
    if (to >= 0) close(to);
    if (from >= 0) close(from);
    to = from = -1;
    if (!child) return;
    for (int i = 0; nicely && i < 60; i++) { if (waitpid(child, NULL, WNOHANG) == child) { child = 0; return; } usleep(50000); }
    kill(child, SIGKILL); waitpid(child, NULL, 0); child = 0;
}

static int lost(void) { drop(0); strlcpy(perr, "The USB link to the player dropped.", sizeof perr); return Y2_LINK_LOST; }

static int start(void) {
    if (child) return 0;
    signal(SIGPIPE, SIG_IGN);
    char exe[4096]; uint32_t n = sizeof exe;
    int a[2], b[2];
    if (_NSGetExecutablePath(exe, &n) || pipe(a)) return -1;
    if (pipe(b)) { close(a[0]); close(a[1]); return -1; }
    posix_spawn_file_actions_t fa; posix_spawnattr_t at;
    posix_spawn_file_actions_init(&fa); posix_spawnattr_init(&at);
    posix_spawnattr_setflags(&at, POSIX_SPAWN_CLOEXEC_DEFAULT);
    posix_spawn_file_actions_adddup2(&fa, a[0], 0);
    posix_spawn_file_actions_adddup2(&fa, b[1], 1);
    posix_spawn_file_actions_addinherit_np(&fa, 2);
    char *argv[] = { exe, "--mtp-helper", NULL };
    extern char **environ;
    int rc = posix_spawn(&child, exe, &fa, &at, argv, environ);
    posix_spawn_file_actions_destroy(&fa); posix_spawnattr_destroy(&at);
    close(a[0]); close(b[1]);
    if (rc) { child = 0; close(a[1]); close(b[0]); return -1; }
    to = a[1]; from = b[0];
    fcntl(to, F_SETFD, FD_CLOEXEC); fcntl(from, F_SETFD, FD_CLOEXEC);
    return 0;
}

struct hooks { y2_list_cb list; y2_walk_cb walk; y2_progress_cb prog; void *ctx; unsigned char *data; };

static int rpc(call_t *c, struct hooks *k, result_t *res) {
    result_t r;
    if (!child) { strlcpy(perr, "The USB link to the player dropped.", sizeof perr); return Y2_LINK_LOST; }
    if (send_frame(to, F_CALL, c, sizeof *c)) return lost();
    for (;;) {
        char h[5]; uint32_t len;
        if (read_all(from, h, 5, QUIET_MS)) return lost();
        memcpy(&len, h + 1, 4);
        if (h[0] == F_ITEM) {
            item_t i; if (len != sizeof i || read_all(from, &i, sizeof i, QUIET_MS)) return lost();
            if (k && k->list) k->list(i.name, i.folder, i.size, k->ctx);
            if (k && k->walk) k->walk(i.id, i.name, i.size, i.mtime, k->ctx);
        } else if (h[0] == F_PROGRESS) {
            prog_t p; if (len != sizeof p || read_all(from, &p, sizeof p, QUIET_MS)) return lost();
            if (k && k->prog) k->prog(p.done, p.total, k->ctx);
        } else if (h[0] == F_RESULT) {
            if (len != sizeof r || read_all(from, &r, sizeof r, QUIET_MS)) return lost();
            if (r.got && (!k || !k->data || r.got > c->len || read_all(from, k->data, r.got, QUIET_MS))) return lost();
            break;
        } else return lost();
    }
    if (r.rc) strlcpy(perr, r.err, sizeof perr);
    if (r.rc == Y2_LINK_LOST) drop(0);
    if (res) *res = r;
    return r.rc;
}

/* Too-long paths must fail, not be cut short and hit another file. */
static call_t mk(uint32_t op) { call_t c; memset(&c, 0, sizeof c); c.op = op; return c; }
#define SET(field, v) do { if (strlcpy(field, (v), sizeof(field)) >= sizeof(field)) { strlcpy(perr, "Its name is too long.", sizeof perr); return Y2_LOCAL_IO; } } while (0)

int y2_open(y2_info *out) {
    if (start()) { strlcpy(perr, "Could not start the helper.", sizeof perr); return Y2_OPEN_FAILED; }
    call_t c = mk(OP_OPEN); result_t r;
    int rc = rpc(&c, NULL, &r);
    if (rc == Y2_OK) { if (out) *out = r.info; } else drop(0);
    return rc;
}
void y2_close(void) { drop(1); }

int y2_list(const char *path, y2_list_cb cb, void *ctx) {
    call_t c = mk(OP_LIST); SET(c.s1, path); struct hooks k = { .list = cb, .ctx = ctx }; return rpc(&c, &k, NULL);
}
int y2_walk(const char *root, y2_walk_cb cb, void *ctx) {
    call_t c = mk(OP_WALK); SET(c.s1, root); struct hooks k = { .walk = cb, .ctx = ctx }; return rpc(&c, &k, NULL);
}
int y2_read(uint32_t id, uint64_t offset, uint32_t len, unsigned char *out, uint32_t *got) {
    call_t c = mk(OP_READ); c.flag1 = id; c.n = offset; c.len = len;
    struct hooks k = { .data = out }; result_t r; *got = 0;
    int rc = rpc(&c, &k, &r);
    if (rc == Y2_OK) *got = r.got;
    return rc;
}
int y2_download(const char *path, uint64_t expect, const char *local, y2_progress_cb cb, void *ctx) {
    call_t c = mk(OP_DOWNLOAD); SET(c.s1, path); SET(c.s2, local); c.n = expect;
    struct hooks k = { .prog = cb, .ctx = ctx }; return rpc(&c, &k, NULL);
}
int y2_put(const char *local, const char *folder, const char *name, int verify, int resume, y2_progress_cb cb, void *ctx) {
    call_t c = mk(OP_PUT); SET(c.s1, local); SET(c.s2, folder); SET(c.s3, name); c.flag1 = (uint32_t)verify; c.flag2 = (uint32_t)resume;
    struct hooks k = { .prog = cb, .ctx = ctx }; return rpc(&c, &k, NULL);
}
int y2_replace(const char *local, const char *path, uint64_t expect, int resume, y2_progress_cb cb, void *ctx) {
    call_t c = mk(OP_REPLACE); SET(c.s1, local); SET(c.s2, path); c.n = expect; c.flag2 = (uint32_t)resume;
    struct hooks k = { .prog = cb, .ctx = ctx }; return rpc(&c, &k, NULL);
}
int y2_finish_swap(const char *path) { call_t c = mk(OP_FINISH); SET(c.s1, path); return rpc(&c, NULL, NULL); }
int y2_delete(const char *path, uint64_t expect) { call_t c = mk(OP_DELETE); SET(c.s1, path); c.n = expect; return rpc(&c, NULL, NULL); }
int y2_delete_empty_folder(const char *path) { call_t c = mk(OP_RMDIR); SET(c.s1, path); return rpc(&c, NULL, NULL); }
