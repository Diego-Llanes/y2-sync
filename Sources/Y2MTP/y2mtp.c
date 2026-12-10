#include "y2mtp.h"
#include <libmtp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

static LIBMTP_mtpdevice_t *dev = NULL;
static uint32_t sd_id = 0;
static char err[512];

static void seterr(const char *m) { snprintf(err, sizeof err, "%s", m); }
const char *y2_last_error(void) { return err; }

static int fill_info(y2_info *out) {
    if (!dev) return Y2_NOT_OPEN;
    LIBMTP_Get_Storage(dev, LIBMTP_STORAGE_SORTBY_NOTSORTED);
    LIBMTP_devicestorage_t *s, *pick = NULL;
    for (s = dev->storage; s; s = s->next) {
        if (s->StorageDescription && (strcasestr(s->StorageDescription, "SD") || strcasestr(s->StorageDescription, "card"))) { pick = s; break; }
    }
    if (!pick) for (s = dev->storage; s; s = s->next) if (s->id == 0xFFFF0002u) { pick = s; break; }
    if (!pick) { seterr("No SD card found on the player."); return Y2_NO_SD; }
    sd_id = pick->id;
    if (out) {
        memset(out, 0, sizeof *out);
        out->storage_id = pick->id;
        out->free_bytes = pick->FreeSpaceInBytes;
        out->total_bytes = pick->MaxCapacity;
        snprintf(out->description, sizeof out->description, "%s", pick->StorageDescription ? pick->StorageDescription : "SD Card");
        char *m = LIBMTP_Get_Modelname(dev);
        snprintf(out->model, sizeof out->model, "%s", m ? m : "Y2");
        free(m);
    }
    return Y2_OK;
}

int y2_open(y2_info *out) {
    static int inited = 0;
    if (!inited) { LIBMTP_Init(); inited = 1; }
    if (dev) return fill_info(out);
    LIBMTP_raw_device_t *raw = NULL; int n = 0;
    LIBMTP_error_number_t e = LIBMTP_Detect_Raw_Devices(&raw, &n);
    if (e != LIBMTP_ERROR_NONE || n < 1) { free(raw); seterr("Player not found over USB."); return Y2_NO_DEVICE; }
    int idx = 0;
    for (int i = 0; i < n; i++) if (raw[i].device_entry.vendor_id == 0x0525) { idx = i; break; }
    dev = LIBMTP_Open_Raw_Device_Uncached(&raw[idx]);
    free(raw);
    if (!dev) { seterr("Could not open the player. Another app may be holding it."); return Y2_OPEN_FAILED; }
    int rc = fill_info(out);
    if (rc) { y2_close(); }
    return rc;
}

void y2_close(void) {
    if (dev) LIBMTP_Release_Device(dev);
    dev = NULL; sd_id = 0;
}

int y2_refresh_info(y2_info *out) { return fill_info(out); }

static LIBMTP_file_t *find_child(uint32_t parent, const char *name, LIBMTP_file_t **list_out) {
    LIBMTP_file_t *list = LIBMTP_Get_Files_And_Folders(dev, sd_id, parent), *t, *hit = NULL;
    for (t = list; t; t = t->next) if (!hit && t->filename && !strcmp(t->filename, name)) hit = t;
    *list_out = list;
    return hit;
}

static void free_list(LIBMTP_file_t *l) {
    while (l) { LIBMTP_file_t *n = l->next; LIBMTP_destroy_file_t(l); l = n; }
}

/* Walks path; create=1 makes missing folders. */
static int walk(const char *path, int create, uint32_t *id_out) {
    char buf[2048]; snprintf(buf, sizeof buf, "%s", path);
    uint32_t cur = 0; char *save = NULL;
    for (char *tok = strtok_r(buf, "/", &save); tok; tok = strtok_r(NULL, "/", &save)) {
        LIBMTP_file_t *list; LIBMTP_file_t *hit = find_child(cur, tok, &list);
        if (hit && hit->filetype != LIBMTP_FILETYPE_FOLDER) { free_list(list); snprintf(err, sizeof err, "'%s' is a file, not a folder.", tok); return Y2_FOLDER_FAILED; }
        uint32_t next = hit ? hit->item_id : 0;
        free_list(list);
        if (!next) {
            if (!create) return Y2_NOT_FOUND;
            char *nm = strdup(tok);
            next = LIBMTP_Create_Folder(dev, nm, cur, sd_id);
            free(nm);
            if (!next) { snprintf(err, sizeof err, "Could not make folder '%s'.", tok); LIBMTP_Clear_Errorstack(dev); return Y2_FOLDER_FAILED; }
        }
        cur = next;
    }
    *id_out = cur;
    return Y2_OK;
}

int y2_list(const char *path, y2_list_cb cb, void *ctx) {
    if (!dev) return Y2_NOT_OPEN;
    uint32_t id = 0;
    if (path && *path) { int rc = walk(path, 0, &id); if (rc) return rc; }
    LIBMTP_file_t *list = LIBMTP_Get_Files_And_Folders(dev, sd_id, id), *t;
    for (t = list; t; t = t->next) cb(t->filename ? t->filename : "", t->filetype == LIBMTP_FILETYPE_FOLDER, t->filesize, ctx);
    free_list(list);
    return Y2_OK;
}

int y2_ensure_folder(const char *path, uint32_t *folder_id) {
    if (!dev) return Y2_NOT_OPEN;
    return walk(path, 1, folder_id);
}

static LIBMTP_filetype_t type_for(const char *name) {
    const char *dot = strrchr(name, '.');
    if (!dot) return LIBMTP_FILETYPE_UNKNOWN;
    dot++;
    if (!strcasecmp(dot, "mp3")) return LIBMTP_FILETYPE_MP3;
    if (!strcasecmp(dot, "flac")) return LIBMTP_FILETYPE_FLAC;
    if (!strcasecmp(dot, "ogg") || !strcasecmp(dot, "opus")) return LIBMTP_FILETYPE_OGG;
    if (!strcasecmp(dot, "m4a") || !strcasecmp(dot, "alac")) return LIBMTP_FILETYPE_M4A;
    if (!strcasecmp(dot, "aac")) return LIBMTP_FILETYPE_AAC;
    if (!strcasecmp(dot, "wav")) return LIBMTP_FILETYPE_WAV;
    if (!strcasecmp(dot, "wma")) return LIBMTP_FILETYPE_WMA;
    if (!strcasecmp(dot, "jpg") || !strcasecmp(dot, "jpeg")) return LIBMTP_FILETYPE_JPEG;
    if (!strcasecmp(dot, "png")) return LIBMTP_FILETYPE_PNG;
    return LIBMTP_FILETYPE_UNKNOWN;
}

struct pctx { y2_progress_cb cb; void *ctx; };
static int progress_tramp(uint64_t const sent, uint64_t const total, void const *const data) {
    const struct pctx *p = data;
    return p->cb ? p->cb(sent, total, p->ctx) : 0;
}

int y2_upload(const char *local, uint32_t parent, const char *name, int verify, y2_progress_cb cb, void *ctx) {
    if (!dev) return Y2_NOT_OPEN;
    LIBMTP_file_t *list; LIBMTP_file_t *hit = find_child(parent, name, &list);
    free_list(list);
    if (hit) return Y2_EXISTS;  /* never overwrite */

    FILE *lf = fopen(local, "rb");
    if (!lf) { snprintf(err, sizeof err, "Cannot read %s", local); return Y2_LOCAL_IO; }
    fseeko(lf, 0, SEEK_END); off_t lsz = ftello(lf); rewind(lf);

    LIBMTP_file_t *nf = LIBMTP_new_file_t();
    nf->filename = strdup(name);
    nf->filesize = (uint64_t)lsz;
    nf->filetype = type_for(name);
    nf->parent_id = parent;
    nf->storage_id = sd_id;
    struct pctx p = { cb, ctx };
    if (LIBMTP_Send_File_From_File(dev, local, nf, progress_tramp, &p)) {
        snprintf(err, sizeof err, "Upload failed for %s", name);
        LIBMTP_Clear_Errorstack(dev);
        /* If a partial object was made by this call, remove it. */
        if (nf->item_id) LIBMTP_Delete_Object(dev, nf->item_id);
        LIBMTP_destroy_file_t(nf); fclose(lf);
        return Y2_UPLOAD_FAILED;
    }
    uint32_t nid = nf->item_id;
    LIBMTP_destroy_file_t(nf);

    int rc = Y2_OK;
    if (verify) {
        const uint32_t CH = 4u << 20;
        unsigned char *lb = malloc(CH);
        uint64_t off = 0;
        while (off < (uint64_t)lsz) {
            uint32_t want = ((uint64_t)lsz - off > CH) ? CH : (uint32_t)((uint64_t)lsz - off);
            unsigned char *rb = NULL; unsigned int got = 0;
            if (LIBMTP_GetPartialObject(dev, nid, off, want, &rb, &got) || got != want ||
                fread(lb, 1, want, lf) != want || memcmp(lb, rb, want)) {
                free(rb); rc = Y2_VERIFY_FAILED; break;
            }
            free(rb); off += want;
        }
        free(lb);
        if (rc) {
            snprintf(err, sizeof err, "Read-back check failed for %s. Removed the bad copy.", name);
            LIBMTP_Clear_Errorstack(dev);
            LIBMTP_Delete_Object(dev, nid); /* only the object this call made */
        }
    }
    fclose(lf);
    return rc;
}

/* ---- library tools ---- */

static void walk_rec(uint32_t parent, const char *prefix, y2_walk_cb cb, void *ctx) {
    LIBMTP_file_t *list = LIBMTP_Get_Files_And_Folders(dev, sd_id, parent), *t;
    for (t = list; t; t = t->next) {
        if (!t->filename || t->filename[0] == '.') continue;
        char p[2048];
        if (*prefix) snprintf(p, sizeof p, "%s/%s", prefix, t->filename); else snprintf(p, sizeof p, "%s", t->filename);
        if (t->filetype == LIBMTP_FILETYPE_FOLDER) {
            if (strcmp(t->filename, "LOST.DIR")) walk_rec(t->item_id, p, cb, ctx);
        } else {
            cb(t->item_id, p, t->filesize, ctx);
        }
    }
    free_list(list);
}

int y2_walk(const char *root, y2_walk_cb cb, void *ctx) {
    if (!dev) return Y2_NOT_OPEN;
    uint32_t id = 0;
    if (root && *root) { int rc = walk(root, 0, &id); if (rc) return rc; }
    walk_rec(id, root ? root : "", cb, ctx);
    return Y2_OK;
}

int y2_read(uint32_t id, uint64_t offset, uint32_t len, unsigned char *out, uint32_t *got) {
    if (!dev) return Y2_NOT_OPEN;
    unsigned char *b = NULL; unsigned int g = 0;
    if (LIBMTP_GetPartialObject(dev, id, offset, len, &b, &g)) { free(b); LIBMTP_Clear_Errorstack(dev); *got = 0; seterr("Partial read failed."); return Y2_UPLOAD_FAILED; }
    if (g > len) g = len;
    memcpy(out, b, g); free(b); *got = g;
    return Y2_OK;
}

int y2_find(const char *path, uint32_t *id, uint64_t *size) {
    if (!dev) return Y2_NOT_OPEN;
    char dir[2048]; snprintf(dir, sizeof dir, "%s", path);
    char *slash = strrchr(dir, '/');
    const char *name = path;
    uint32_t parent = 0;
    if (slash) {
        *slash = 0; name = path + (slash - dir) + 1;
        int rc = walk(dir, 0, &parent);
        if (rc) { seterr("Its folder is not on the player anymore."); return rc; }
    }
    LIBMTP_file_t *list; LIBMTP_file_t *hit = find_child(parent, name, &list);
    int ok = hit && hit->filetype != LIBMTP_FILETYPE_FOLDER;
    if (ok) { *id = hit->item_id; *size = hit->filesize; }
    free_list(list);
    if (!ok) { seterr("It is not on the player anymore."); return Y2_NOT_FOUND; }
    return Y2_OK;
}

int y2_download(uint32_t id, const char *local) {
    if (!dev) return Y2_NOT_OPEN;
    if (LIBMTP_Get_File_To_File(dev, id, local, NULL, NULL)) { LIBMTP_Clear_Errorstack(dev); seterr("Download failed."); return Y2_UPLOAD_FAILED; }
    return Y2_OK;
}

int y2_replace(const char *local, uint32_t id, uint32_t *new_id) {
    if (!dev) return Y2_NOT_OPEN;
    LIBMTP_file_t *orig = LIBMTP_Get_Filemetadata(dev, id);
    if (!orig) { seterr("Original file not found on the player."); LIBMTP_Clear_Errorstack(dev); return Y2_NOT_FOUND; }
    char name[1024], tmp[1100];
    snprintf(name, sizeof name, "%s", orig->filename);
    snprintf(tmp, sizeof tmp, "%s.y2sync-tmp", orig->filename);
    uint32_t parent = orig->parent_id;
    LIBMTP_destroy_file_t(orig);

    /* upload + full read-back; on mismatch y2_upload removes its own temp file */
    int rc = y2_upload(local, parent, tmp, 1, NULL, NULL);
    if (rc == Y2_EXISTS) { snprintf(err, sizeof err, "A leftover %s is in the way; nothing changed.", tmp); return rc; }
    if (rc) return rc;

    /* find the temp object's id */
    LIBMTP_file_t *list; LIBMTP_file_t *hit = find_child(parent, tmp, &list);
    uint32_t tid = hit ? hit->item_id : 0;
    free_list(list);
    if (!tid) { seterr("Uploaded copy vanished; original untouched."); return Y2_UPLOAD_FAILED; }

    if (LIBMTP_Delete_Object(dev, id)) {
        LIBMTP_Clear_Errorstack(dev);
        LIBMTP_Delete_Object(dev, tid);  /* keep the card as it was */
        snprintf(err, sizeof err, "Could not remove the old %s; nothing changed.", name);
        return Y2_DELETE_FAILED;
    }
    LIBMTP_file_t *tf = LIBMTP_Get_Filemetadata(dev, tid);
    if (!tf || LIBMTP_Set_File_Name(dev, tf, name)) {
        if (tf) LIBMTP_destroy_file_t(tf);
        LIBMTP_Clear_Errorstack(dev);
        snprintf(err, sizeof err, "Fixed file is on the player but still named %s. Rename it to %s.", tmp, name);
        return Y2_RENAME_FAILED;
    }
    LIBMTP_destroy_file_t(tf);
    if (new_id) *new_id = tid;
    return Y2_OK;
}
