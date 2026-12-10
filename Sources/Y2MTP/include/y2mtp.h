#ifndef Y2MTP_H
#define Y2MTP_H
#include <stdint.h>

/* Talks to the Y2 over MTP. SD card only.
 *
 * libmtp can hang or crash when the USB link drops, so it runs in a helper
 * process (this same program started with --mtp-helper). Every call here is
 * sent to the helper. If the helper dies or goes quiet it is killed and the
 * call returns Y2_LINK_LOST: call y2_open again and retry.
 *
 * Not thread safe: call everything from one serial queue. Everything goes by
 * SD path, because MTP ids do not survive a reconnect. */

typedef struct {
    uint32_t storage_id;
    uint64_t free_bytes;
    uint64_t total_bytes;
    char description[128];
    char model[128];
} y2_info;

enum {
    Y2_OK = 0, Y2_NO_DEVICE, Y2_OPEN_FAILED, Y2_NO_SD, Y2_NOT_FOUND, Y2_EXISTS,
    Y2_UPLOAD_FAILED, Y2_VERIFY_FAILED, Y2_LOCAL_IO, Y2_FOLDER_FAILED, Y2_NOT_OPEN,
    Y2_DELETE_FAILED, Y2_RENAME_FAILED, Y2_LINK_LOST, Y2_CHANGED,
};

typedef void (*y2_list_cb)(const char *name, int is_folder, uint64_t size, void *ctx);
typedef void (*y2_walk_cb)(uint32_t id, const char *path, uint64_t size, int64_t mtime, void *ctx);
typedef void (*y2_progress_cb)(uint64_t done, uint64_t total, void *ctx);

int  y2_helper_main(void);           /* body of the helper process */

int  y2_open(y2_info *out);
void y2_close(void);
const char *y2_last_error(void);

/* Children of an SD path like "Music". "" = SD root. */
int  y2_list(const char *path, y2_list_cb cb, void *ctx);
/* Every file under root, skipping LOST.DIR and dot files. */
int  y2_walk(const char *root, y2_walk_cb cb, void *ctx);
/* Reads part of a file. The id must come from a y2_walk in this connection. */
int  y2_read(uint32_t id, uint64_t offset, uint32_t len, unsigned char *out, uint32_t *got);
int  y2_download(const char *path, uint64_t expect_size, const char *local, y2_progress_cb cb, void *ctx);

/* Adds a file, making folders as needed. Never overwrites: Y2_EXISTS if the
 * name is taken. cb is called with done=0 just before the first byte is sent.
 * resume=1 means an earlier call of this job got that far and then lost the
 * link: a same-name file is then ours, so it is checked and kept, or replaced. */
int  y2_put(const char *local, const char *folder, const char *name, int verify, int resume,
            y2_progress_cb cb, void *ctx);

/* Swaps the file at path for local: sends it as "<name>.y2sync-tmp", reads it
 * all back and compares, then deletes the original and renames. Up to the
 * delete the original is untouched. Safe to call again after Y2_LINK_LOST
 * with resume=1: it carries on from where it stopped. */
int  y2_replace(const char *local, const char *path, uint64_t expect_size, int resume,
                y2_progress_cb cb, void *ctx);
/* Finishes a swap that was cut off after the delete: renames
 * "<path>.y2sync-tmp" to path, only if path is missing. */
int  y2_finish_swap(const char *path);

/* Deletes one file, only if its size is what the caller expects. */
int  y2_delete(const char *path, uint64_t expect_size);
/* Deletes a folder at least two levels deep, only if it is empty. */
int  y2_delete_empty_folder(const char *path);

#endif
