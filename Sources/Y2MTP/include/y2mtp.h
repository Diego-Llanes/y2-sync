#ifndef Y2MTP_H
#define Y2MTP_H
#include <stdint.h>

/* Talks to the Y2 over MTP. SD card only. Adds files; never deletes or
 * overwrites anything it did not upload in this same call. Not thread safe:
 * call everything from one serial queue. */

typedef struct {
    uint32_t storage_id;
    uint64_t free_bytes;
    uint64_t total_bytes;
    char description[128];
    char model[128];
} y2_info;

typedef void (*y2_list_cb)(const char *name, int is_folder, uint64_t size, void *ctx);
typedef int (*y2_progress_cb)(uint64_t sent, uint64_t total, void *ctx); /* return nonzero to cancel */

enum {
    Y2_OK = 0,
    Y2_NO_DEVICE = 1,
    Y2_OPEN_FAILED = 2,
    Y2_NO_SD = 3,
    Y2_NOT_FOUND = 4,
    Y2_EXISTS = 5,
    Y2_UPLOAD_FAILED = 6,
    Y2_VERIFY_FAILED = 7,
    Y2_LOCAL_IO = 8,
    Y2_FOLDER_FAILED = 9,
    Y2_NOT_OPEN = 10,
    Y2_DELETE_FAILED = 11,
    Y2_RENAME_FAILED = 12,
};

int  y2_open(y2_info *out);          /* detect + open uncached; fills info about the SD card */
void y2_close(void);
int  y2_refresh_info(y2_info *out);
/* Lists children of an SD path like "Music" or "Music/Album". "" = SD root. */
int  y2_list(const char *path, y2_list_cb cb, void *ctx);
/* Finds or creates each folder of path; writes the final folder id. */
int  y2_ensure_folder(const char *path, uint32_t *folder_id);
/* Uploads local file as parent/name. Refuses if name already exists there.
 * With verify, reads the whole upload back and compares bytes; on mismatch it
 * deletes only the object it just made. */
int  y2_upload(const char *local, uint32_t parent, const char *name, int verify,
               y2_progress_cb cb, void *ctx);
const char *y2_last_error(void);

/* Walks the SD card from root ("" = whole card), skipping LOST.DIR, .Trashes
 * and dot folders. Reports every file with its full path ("Music/A/b.mp3"). */
typedef void (*y2_walk_cb)(uint32_t id, const char *path, uint64_t size, void *ctx);
int  y2_walk(const char *root, y2_walk_cb cb, void *ctx);
/* Reads part of a file. out must hold len bytes. */
int  y2_read(uint32_t id, uint64_t offset, uint32_t len, unsigned char *out, uint32_t *got);
/* Finds a file by SD path. Ids are only good after its folder was listed in
 * THIS connection, so call this before y2_download or y2_replace. */
int  y2_find(const char *path, uint32_t *id, uint64_t *size);
int  y2_download(uint32_t id, const char *local);
/* Swaps the file `id` for `local`: uploads it as a temp file beside the
 * original, reads it all back and compares, then deletes the original and
 * renames the temp file. If anything before the delete fails, the original
 * is untouched and the temp file is removed. */
int  y2_replace(const char *local, uint32_t id, uint32_t *new_id);

#endif
