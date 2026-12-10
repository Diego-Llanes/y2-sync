/* The libmtp side. Only the helper process calls these. */
#ifndef Y2REAL_H
#define Y2REAL_H
#include "y2mtp.h"
int  real_open(y2_info *out);
void real_close(void);
const char *real_error(void);
int  real_list(const char *path, y2_list_cb cb, void *ctx);
int  real_walk(const char *root, y2_walk_cb cb, void *ctx);
int  real_read(uint32_t id, uint64_t offset, uint32_t len, unsigned char *out, uint32_t *got);
int  real_download(const char *path, uint64_t expect, const char *local, y2_progress_cb cb, void *ctx);
int  real_put(const char *local, const char *folder, const char *name, int verify, int resume, y2_progress_cb cb, void *ctx);
int  real_replace(const char *local, const char *path, uint64_t expect, int resume, y2_progress_cb cb, void *ctx);
int  real_finish_swap(const char *path);
int  real_delete(const char *path, uint64_t expect);
int  real_delete_empty_folder(const char *path);
#endif
