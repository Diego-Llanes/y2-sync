#include "y2real.h"
#include <CoreFoundation/CoreFoundation.h>
#include <libmtp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>

#define TMP_SUFFIX ".y2sync-tmp"
#define CHUNK (1u << 20)

static LIBMTP_mtpdevice_t *dev = NULL;
static uint32_t sd_id = 0;
static char err[1024];

static int fail(int rc, const char *m) { snprintf(err, sizeof err, "%s", m); if (dev) LIBMTP_Clear_Errorstack(dev); return rc; }
static int lost(void) { return fail(Y2_LINK_LOST, "The USB link to the player dropped."); }
const char *real_error(void) { return err; }

/* A failed call means either "no" or "the link is dead". Ask something simple to tell them apart. */
static int alive(void) {
    if (!dev) return 0;
    LIBMTP_Clear_Errorstack(dev);
    int ok = LIBMTP_Get_Storage(dev, LIBMTP_STORAGE_SORTBY_NOTSORTED) == 0 && dev->storage;
    LIBMTP_Clear_Errorstack(dev);
    return ok;
}
static int failed(int rc, const char *m) { return alive() ? fail(rc, m) : lost(); }

static int fill_info(y2_info *out) {
    if (!dev) return fail(Y2_NOT_OPEN, "The player is not open.");
    if (LIBMTP_Get_Storage(dev, LIBMTP_STORAGE_SORTBY_NOTSORTED)) return lost();
    LIBMTP_devicestorage_t *s, *pick = NULL;
    for (s = dev->storage; s; s = s->next)
        if (s->StorageDescription && (strcasestr(s->StorageDescription, "SD") || strcasestr(s->StorageDescription, "card"))) { pick = s; break; }
    if (!pick) for (s = dev->storage; s; s = s->next) if (s->id == 0xFFFF0002u) { pick = s; break; }
    if (!pick) return fail(Y2_NO_SD, "No SD card found on the player.");
    sd_id = pick->id;
    memset(out, 0, sizeof *out);
    out->storage_id = pick->id;
    out->free_bytes = pick->FreeSpaceInBytes;
    out->total_bytes = pick->MaxCapacity;
    snprintf(out->description, sizeof out->description, "%s", pick->StorageDescription ? pick->StorageDescription : "SD Card");
    char *m = LIBMTP_Get_Modelname(dev);
    snprintf(out->model, sizeof out->model, "%s", m ? m : "Y2");
    free(m);
    return Y2_OK;
}

int real_open(y2_info *out) {
    if (dev) return fill_info(out);
    LIBMTP_Init();
    LIBMTP_raw_device_t *raw = NULL; int n = 0;
    LIBMTP_error_number_t e = LIBMTP_Detect_Raw_Devices(&raw, &n);
    if (e != LIBMTP_ERROR_NONE || n < 1) { free(raw); return fail(Y2_NO_DEVICE, "Player not found over USB."); }
    int idx = -1;
    for (int i = 0; i < n; i++) if (raw[i].device_entry.vendor_id == 0x0525 && raw[i].device_entry.product_id == 0xa4aa) { idx = i; break; }
    if (idx < 0) { free(raw); return fail(Y2_NO_DEVICE, "Player not found over USB."); }
    dev = LIBMTP_Open_Raw_Device_Uncached(&raw[idx]);
    free(raw);
    if (!dev) return fail(Y2_OPEN_FAILED, "Could not open the player. Another app may be holding it.");
    return fill_info(out);
}

void real_close(void) { if (dev) LIBMTP_Release_Device(dev); dev = NULL; sd_id = 0; }

/* ---- names and lists ---- */

/* The card ignores case, and the Mac may spell "é" as two characters. */
static int same_name(const char *a, const char *b) {
    if (!strcmp(a, b)) return 1;
    CFStringRef x = CFStringCreateWithCString(NULL, a, kCFStringEncodingUTF8), y = CFStringCreateWithCString(NULL, b, kCFStringEncodingUTF8);
    int same = x && y && CFStringCompare(x, y, kCFCompareCaseInsensitive | kCFCompareNonliteral) == kCFCompareEqualTo;
    if (x) CFRelease(x);
    if (y) CFRelease(y);
    return same;
}

static void free_list(LIBMTP_file_t *l) { while (l) { LIBMTP_file_t *n = l->next; LIBMTP_destroy_file_t(l); l = n; } }

/* Lists a folder. On a dropped link libmtp returns a short or empty list with
 * no error, which would look like deleted files, so the count is checked. */
static int children(uint32_t parent, LIBMTP_file_t **out) {
    *out = NULL;
    uint32_t *ids = NULL;
    int want = LIBMTP_Get_Children(dev, sd_id, parent, &ids);
    if (want < 0) return lost();
    free(ids);
    LIBMTP_file_t *l = LIBMTP_Get_Files_And_Folders(dev, sd_id, parent), *t;
    int got = 0;
    for (t = l; t; t = t->next) got++;
    if (got != want || LIBMTP_Get_Errorstack(dev)) { free_list(l); return lost(); }
    *out = l;
    return Y2_OK;
}

/* Exact name first, then the loose match. */
static LIBMTP_file_t *pick(LIBMTP_file_t *l, const char *name) {
    for (LIBMTP_file_t *t = l; t; t = t->next) if (t->filename && !strcmp(t->filename, name)) return t;
    for (LIBMTP_file_t *t = l; t; t = t->next) if (t->filename && same_name(t->filename, name)) return t;
    return NULL;
}

static int is_folder(LIBMTP_file_t *f) { return f->filetype == LIBMTP_FILETYPE_FOLDER; }

/* Finds a folder by path; create=1 makes the missing ones. */
static int folder_id(const char *path, int create, uint32_t *out) {
    char buf[2048], *save = NULL; snprintf(buf, sizeof buf, "%s", path);
    uint32_t cur = 0;
    for (char *tok = strtok_r(buf, "/", &save); tok; tok = strtok_r(NULL, "/", &save)) {
        LIBMTP_file_t *list; int rc = children(cur, &list);
        if (rc) return rc;
        LIBMTP_file_t *hit = pick(list, tok);
        uint32_t next = hit ? hit->item_id : 0; int dir = hit && is_folder(hit);
        free_list(list);
        if (hit && !dir) return fail(Y2_FOLDER_FAILED, "A file has the folder's name.");
        if (!next) {
            if (!create) return fail(Y2_NOT_FOUND, "Its folder is not on the player.");
            char *nm = strdup(tok);
            next = LIBMTP_Create_Folder(dev, nm, cur, sd_id);
            free(nm);
            if (!next) return failed(Y2_FOLDER_FAILED, "Could not make the folder on the player.");
        }
        cur = next;
    }
    *out = cur;
    return Y2_OK;
}

struct where { uint32_t folder; char name[1024]; };
static int locate(const char *path, struct where *w) {
    char dir[2048]; snprintf(dir, sizeof dir, "%s", path);
    char *slash = strrchr(dir, '/');
    snprintf(w->name, sizeof w->name, "%s", slash ? slash + 1 : dir);
    w->folder = 0;
    if (!slash) return Y2_OK;
    *slash = 0;
    return folder_id(dir, 0, &w->folder);
}

struct found { uint32_t id; uint64_t size; };
/* e->id is 0 when there is no such file. */
static int look(uint32_t folder, const char *name, struct found *e) {
    LIBMTP_file_t *list; int rc = children(folder, &list);
    if (rc) return rc;
    LIBMTP_file_t *hit = pick(list, name);
    e->id = hit && !is_folder(hit) ? hit->item_id : 0;
    e->size = e->id ? hit->filesize : 0;
    int dir = hit && is_folder(hit);
    free_list(list);
    return dir ? fail(Y2_FOLDER_FAILED, "A folder has the file's name.") : Y2_OK;
}

int real_list(const char *path, y2_list_cb cb, void *ctx) {
    uint32_t id = 0; int rc = folder_id(path, 0, &id);
    if (rc) return rc;
    LIBMTP_file_t *list; if ((rc = children(id, &list))) return rc;
    for (LIBMTP_file_t *t = list; t; t = t->next) cb(t->filename ? t->filename : "", is_folder(t), t->filesize, ctx);
    free_list(list);
    return Y2_OK;
}

static int walk_rec(uint32_t parent, const char *prefix, y2_walk_cb cb, void *ctx) {
    LIBMTP_file_t *list; int rc = children(parent, &list);
    if (rc) return rc;
    for (LIBMTP_file_t *t = list; t && !rc; t = t->next) {
        if (!t->filename || t->filename[0] == '.') continue;
        char p[2048];
        snprintf(p, sizeof p, *prefix ? "%s/%s" : "%s%s", prefix, t->filename);
        if (!is_folder(t)) cb(t->item_id, p, t->filesize, (int64_t)t->modificationdate, ctx);
        else if (strcmp(t->filename, "LOST.DIR")) rc = walk_rec(t->item_id, p, cb, ctx);
    }
    free_list(list);
    return rc;
}

int real_walk(const char *root, y2_walk_cb cb, void *ctx) {
    uint32_t id = 0; int rc = folder_id(root, 0, &id);
    return rc ? rc : walk_rec(id, root, cb, ctx);
}

/* ---- reading ---- */

int real_read(uint32_t id, uint64_t offset, uint32_t len, unsigned char *out, uint32_t *got) {
    unsigned char *b = NULL; unsigned int g = 0;
    *got = 0;
    if (LIBMTP_GetPartialObject(dev, id, offset, len, &b, &g)) { free(b); return failed(Y2_NOT_FOUND, "Could not read from the player."); }
    if (g > len) g = len;
    if (b) memcpy(out, b, g);
    free(b); *got = g;
    return Y2_OK;
}

struct prog { y2_progress_cb cb; void *ctx; uint64_t base, total, last; };
static void tell(struct prog *p, uint64_t done) {
    if (!p->cb || (done && done != p->total && done < p->last + (256u << 10))) return;
    p->last = done; p->cb(p->base + done, p->total, p->ctx);
}
static int tramp(uint64_t const sent, uint64_t const total, void const *const data) {
    (void)total; tell((struct prog *)data, sent); return 0;
}

int real_download(const char *path, uint64_t expect, const char *local, y2_progress_cb cb, void *ctx) {
    struct where w; struct found e; int rc;
    if ((rc = locate(path, &w)) || (rc = look(w.folder, w.name, &e))) return rc;
    if (!e.id) return fail(Y2_NOT_FOUND, "It is not on the player anymore.");
    if (e.size != expect) return fail(Y2_CHANGED, "It changed on the player since the scan. Scan again.");
    struct prog p = { cb, ctx, 0, e.size, 0 };
    if (LIBMTP_Get_File_To_File(dev, e.id, local, tramp, &p)) return failed(Y2_LOCAL_IO, "Could not copy it off the player.");
    struct stat st;
    if (stat(local, &st) || (uint64_t)st.st_size != e.size) return failed(Y2_LOCAL_IO, "The copy off the player came out short.");
    return Y2_OK;
}

/* Reads a file back and compares it with the local one. */
static int same_bytes(const char *local, uint32_t id, uint64_t size, struct prog *p) {
    struct stat st;
    if (stat(local, &st)) return fail(Y2_LOCAL_IO, "Cannot read the file on this Mac.");
    if ((uint64_t)st.st_size != size) return fail(Y2_VERIFY_FAILED, "Read-back check failed.");
    FILE *f = fopen(local, "rb");
    if (!f) return fail(Y2_LOCAL_IO, "Cannot read the file on this Mac.");
    unsigned char *a = malloc(CHUNK);
    int rc = Y2_OK;
    for (uint64_t off = 0; off < size && !rc;) {
        uint32_t n = size - off > CHUNK ? CHUNK : (uint32_t)(size - off);
        unsigned char *b = NULL; unsigned int got = 0;
        if (LIBMTP_GetPartialObject(dev, id, off, n, &b, &got) || got != n) rc = failed(Y2_VERIFY_FAILED, "Read-back check failed.");
        else if (fread(a, 1, n, f) != n) rc = fail(Y2_LOCAL_IO, "Cannot read the file on this Mac.");
        else if (memcmp(a, b, n)) rc = fail(Y2_VERIFY_FAILED, "Read-back check failed.");
        free(b); off += n;
        tell(p, off);
    }
    free(a); fclose(f);
    return rc;
}

/* ---- writing ---- */

static LIBMTP_filetype_t type_for(const char *name) {
    static const struct { const char *ext; LIBMTP_filetype_t t; } map[] = {
        {"mp3", LIBMTP_FILETYPE_MP3}, {"flac", LIBMTP_FILETYPE_FLAC}, {"ogg", LIBMTP_FILETYPE_OGG}, {"opus", LIBMTP_FILETYPE_OGG},
        {"m4a", LIBMTP_FILETYPE_M4A}, {"alac", LIBMTP_FILETYPE_M4A}, {"aac", LIBMTP_FILETYPE_AAC}, {"wav", LIBMTP_FILETYPE_WAV},
        {"wma", LIBMTP_FILETYPE_WMA}, {"jpg", LIBMTP_FILETYPE_JPEG}, {"jpeg", LIBMTP_FILETYPE_JPEG}, {"png", LIBMTP_FILETYPE_PNG} };
    const char *dot = strrchr(name, '.');
    if (dot) for (size_t i = 0; i < sizeof map / sizeof *map; i++) if (!strcasecmp(dot + 1, map[i].ext)) return map[i].t;
    return LIBMTP_FILETYPE_UNKNOWN;
}

/* Sends local as folder/name (which must not exist) and checks it.
 * On failure with a live link, removes what it sent. */
static int send_new(const char *local, uint32_t folder, const char *name, int verify, y2_progress_cb cb, void *ctx) {
    struct stat st;
    if (stat(local, &st)) return fail(Y2_LOCAL_IO, "Cannot read the file on this Mac.");
    uint64_t size = (uint64_t)st.st_size, total = verify ? size * 2 : size;
    LIBMTP_file_t *nf = LIBMTP_new_file_t();
    nf->filename = strdup(name); nf->filesize = size; nf->filetype = type_for(name);
    nf->parent_id = folder; nf->storage_id = sd_id;
    struct prog p = { cb, ctx, 0, total, 0 };
    if (cb) cb(0, total, ctx);
    int bad = LIBMTP_Send_File_From_File(dev, local, nf, tramp, &p);
    uint32_t id = nf->item_id;
    LIBMTP_destroy_file_t(nf);
    int rc = Y2_OK;
    if (bad) rc = failed(Y2_UPLOAD_FAILED, "Could not send it to the player.");
    else if (verify) { struct prog q = { cb, ctx, size, total, 0 }; rc = same_bytes(local, id, size, &q); }
    if (rc && rc != Y2_LINK_LOST && id) { LIBMTP_Delete_Object(dev, id); LIBMTP_Clear_Errorstack(dev); }
    return rc;
}

int real_put(const char *local, const char *folder, const char *name, int verify, int resume, y2_progress_cb cb, void *ctx) {
    uint32_t fid; struct found e; int rc;
    if ((rc = folder_id(folder, 1, &fid)) || (rc = look(fid, name, &e))) return rc;
    if (e.id) {
        if (!resume) return fail(Y2_EXISTS, "Already on the player.");
        struct prog p = { cb, ctx, 0, e.size * 2, 0 };
        if ((rc = same_bytes(local, e.id, e.size, &p)) == Y2_OK) return Y2_OK;
        if (rc != Y2_VERIFY_FAILED) return rc;
        if (LIBMTP_Delete_Object(dev, e.id)) return failed(Y2_DELETE_FAILED, "Could not remove the half-sent copy.");
    }
    return send_new(local, fid, name, verify, cb, ctx);
}

static int rename_to(uint32_t id, const char *name) {
    LIBMTP_file_t *f = LIBMTP_Get_Filemetadata(dev, id);
    if (!f) return failed(Y2_RENAME_FAILED, "Could not rename the new copy.");
    int bad = LIBMTP_Set_File_Name(dev, f, name);
    LIBMTP_destroy_file_t(f);
    return bad ? failed(Y2_RENAME_FAILED, "The new copy is safe on the player but could not be renamed. Scan again to finish.") : Y2_OK;
}

int real_replace(const char *local, const char *path, uint64_t expect, int resume, y2_progress_cb cb, void *ctx) {
    struct where w; struct found orig, tmp; int rc; char tname[1100];
    if ((rc = locate(path, &w))) return rc;
    snprintf(tname, sizeof tname, "%s%s", w.name, TMP_SUFFIX);
    if ((rc = look(w.folder, w.name, &orig)) || (rc = look(w.folder, tname, &tmp))) return rc;
    struct prog quiet = { cb, ctx, 0, expect * 3, 0 };

    if (orig.id && !tmp.id && resume) { /* the swap may have finished just as the link dropped */
        rc = same_bytes(local, orig.id, orig.size, &quiet);
        if (rc == Y2_OK) return Y2_OK;
        if (rc != Y2_VERIFY_FAILED) return rc;
    }
    if (!orig.id && !tmp.id) return fail(Y2_NOT_FOUND, "It is not on the player anymore.");
    if (orig.id && orig.size != expect) return fail(Y2_CHANGED, "It changed on the player since the scan. Scan again.");

    int ready = 0;
    if (tmp.id) {
        rc = same_bytes(local, tmp.id, tmp.size, &quiet);
        if (rc == Y2_OK) ready = 1;
        else if (rc != Y2_VERIFY_FAILED) return rc;
        else if (!orig.id) return fail(Y2_NOT_FOUND, "Only a half-finished copy is on the player. Scan again.");
        else if (LIBMTP_Delete_Object(dev, tmp.id)) return failed(Y2_DELETE_FAILED, "A leftover temp file is in the way; nothing changed.");
    }
    if (!ready) {
        if ((rc = send_new(local, w.folder, tname, 1, cb, ctx))) return rc;
        if ((rc = look(w.folder, tname, &tmp))) return rc;
        if (!tmp.id) return fail(Y2_UPLOAD_FAILED, "The new copy vanished; the original is untouched.");
    }
    if (orig.id && LIBMTP_Delete_Object(dev, orig.id)) {
        if (!alive()) return lost();
        LIBMTP_Delete_Object(dev, tmp.id); /* keep the card as it was */
        return fail(Y2_DELETE_FAILED, "Could not remove the old copy; nothing changed.");
    }
    if ((rc = rename_to(tmp.id, w.name))) return rc;
    if ((rc = look(w.folder, w.name, &orig))) return rc;
    return orig.id && orig.size == tmp.size ? Y2_OK : fail(Y2_RENAME_FAILED, "The new copy is on the player but its name did not stick. Scan again to finish.");
}

int real_finish_swap(const char *path) {
    struct where w; struct found orig, tmp; int rc; char tname[1100];
    if ((rc = locate(path, &w))) return rc;
    snprintf(tname, sizeof tname, "%s%s", w.name, TMP_SUFFIX);
    if ((rc = look(w.folder, w.name, &orig)) || (rc = look(w.folder, tname, &tmp))) return rc;
    if (orig.id) return fail(Y2_EXISTS, "The original is still there.");
    if (!tmp.id) return fail(Y2_NOT_FOUND, "No leftover copy.");
    return rename_to(tmp.id, w.name);
}

int real_delete(const char *path, uint64_t expect) {
    struct where w; struct found e; int rc;
    if ((rc = locate(path, &w)) || (rc = look(w.folder, w.name, &e))) return rc;
    if (!e.id) return fail(Y2_NOT_FOUND, "It is not on the player anymore.");
    if (e.size != expect) return fail(Y2_CHANGED, "It changed on the player since the scan. Scan again.");
    return LIBMTP_Delete_Object(dev, e.id) ? failed(Y2_DELETE_FAILED, "The player would not delete it.") : Y2_OK;
}

int real_delete_empty_folder(const char *path) {
    if (!strchr(path, '/')) return fail(Y2_DELETE_FAILED, "Will not delete a top folder.");
    uint32_t id = 0; LIBMTP_file_t *list; int rc;
    if ((rc = folder_id(path, 0, &id)) || (rc = children(id, &list))) return rc;
    int empty = list == NULL;
    free_list(list);
    if (!id || !empty) return fail(Y2_DELETE_FAILED, "The folder is not empty.");
    return LIBMTP_Delete_Object(dev, id) ? failed(Y2_DELETE_FAILED, "The player would not delete the folder.") : Y2_OK;
}
