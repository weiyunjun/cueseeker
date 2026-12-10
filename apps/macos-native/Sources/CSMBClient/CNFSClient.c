#include "CSMBInternal.h"

#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include <nfsc/libnfs.h>
#include <nfsc/libnfs-raw-mount.h>
#include <nfsc/libnfs-raw-nfs.h>
#include <nfsc/libnfs-raw-nfs4.h>

#define CNFS_EXPORT_CACHE_CAP 16
#define CNFS_EXPORT_CACHE_TTL 300
#define CNFS_MOUNT_POOL_CAP 8
#define CNFS_MOUNT_POOL_TTL 120

typedef struct {
    char *host;
    char **exports;
    size_t count;
    time_t fetched_at;
} cnfs_export_cache_entry_t;

typedef struct {
    char *host;
    char *mount_export;
    int version;
    struct nfs_context *nfs;
    time_t last_used;
} cnfs_pooled_mount_t;

typedef struct {
    struct nfs_context *nfs;
    char *host;
    char *mount_export;
    char *subpath;
    int version;
    int was_reused;
} cnfs_mount_handle_t;

static pthread_mutex_t g_cnfs_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t g_cnfs_mount_mutex = PTHREAD_MUTEX_INITIALIZER;
static cnfs_export_cache_entry_t g_export_cache[CNFS_EXPORT_CACHE_CAP];
static cnfs_pooled_mount_t g_mount_pool[CNFS_MOUNT_POOL_CAP];

static void cnfs_set_error(char **out_error_message, const char *msg) {
    csmb_internal_set_error(out_error_message, msg, "NFS operation failed");
}

static csmb_error_code_t cnfs_classify_error(struct nfs_context *nfs, int rc, int is_mount_op) {
    int err = rc < 0 ? -rc : rc;
    const char *msg = nfs ? nfs_get_error(nfs) : NULL;

    if (msg && (strstr(msg, "MNT3ERR_ACCES") != NULL ||
                strstr(msg, "MNT3ERR_PERM") != NULL)) {
        return CSMB_ERR_AUTH;
    }
    if (err == EACCES || err == EPERM ||
        (msg && (strstr(msg, "NFS3ERR_ACCES") != NULL ||
                 strstr(msg, "NFS3ERR_PERM") != NULL ||
                 strstr(msg, "NFS4ERR_ACCESS") != NULL ||
                 strstr(msg, "NFS4ERR_PERM") != NULL ||
                 strstr(msg, "Permission denied") != NULL))) {
        return is_mount_op ? CSMB_ERR_AUTH : CSMB_ERR_PERMISSION_DENIED;
    }
    if (err == ENOENT ||
        (msg && (strstr(msg, "NFS3ERR_NOENT") != NULL ||
                 strstr(msg, "NFS4ERR_NOENT") != NULL ||
                 strstr(msg, "MNT3ERR_NOENT") != NULL ||
                 strstr(msg, "No such file") != NULL))) {
        return CSMB_ERR_NOT_FOUND;
    }
    if (err == ENOTDIR ||
        (msg && (strstr(msg, "NFS3ERR_NOTDIR") != NULL ||
                 strstr(msg, "NFS4ERR_NOTDIR") != NULL ||
                 strstr(msg, "MNT3ERR_NOTDIR") != NULL ||
                 strstr(msg, "Not a directory") != NULL))) {
        return CSMB_ERR_NOT_DIR;
    }
    if (err == EEXIST ||
        (msg && (strstr(msg, "NFS3ERR_EXIST") != NULL ||
                 strstr(msg, "NFS4ERR_EXIST") != NULL))) {
        return CSMB_ERR_EXISTS;
    }
    if (err == EINVAL || err == EILSEQ) {
        return CSMB_ERR_INVALID_NAME;
    }
    return CSMB_ERR_CONNECTION;
}

static char *cnfs_normalize_abs_path(const char *rel_path) {
    const char *p = csmb_internal_trim_leading_slashes(rel_path);
    size_t len = strlen(p);
    while (len > 0 && p[len - 1] == '/') {
        len--;
    }
    char *abs_path = (char *)malloc(len + 2);
    if (!abs_path) {
        return strdup("/");
    }
    abs_path[0] = '/';
    if (len > 0) {
        memcpy(abs_path + 1, p, len);
    }
    abs_path[len + 1] = '\0';
    return abs_path;
}

static struct nfs_context *cnfs_create_context(int version) {
    struct nfs_context *nfs = nfs_init_context();
    if (!nfs) {
        return NULL;
    }
    nfs_set_version(nfs, version);
    nfs_set_timeout(nfs, 15000);
    nfs_set_uid(nfs, (int)getuid());
    nfs_set_gid(nfs, (int)getgid());
    return nfs;
}

static void cnfs_get_exports_cached(
    const char *host,
    int force_refresh,
    char ***out_exports,
    size_t *out_count
) {
    *out_exports = NULL;
    *out_count = 0;
    if (!host || !host[0]) {
        return;
    }

    time_t now = time(NULL);
    if (!force_refresh) {
        pthread_mutex_lock(&g_cnfs_mutex);
        for (size_t i = 0; i < CNFS_EXPORT_CACHE_CAP; i++) {
            if (g_export_cache[i].host &&
                strcmp(g_export_cache[i].host, host) == 0 &&
                (now - g_export_cache[i].fetched_at) < CNFS_EXPORT_CACHE_TTL &&
                g_export_cache[i].count > 0) {
                *out_exports = csmb_internal_copy_string_array(
                    g_export_cache[i].exports,
                    g_export_cache[i].count
                );
                *out_count = *out_exports ? g_export_cache[i].count : 0;
                pthread_mutex_unlock(&g_cnfs_mutex);
                return;
            }
        }
        pthread_mutex_unlock(&g_cnfs_mutex);
    }

    pthread_mutex_lock(&g_cnfs_mount_mutex);
    struct exportnode *exports = mount_getexports_timeout(host, 5000);
    pthread_mutex_unlock(&g_cnfs_mount_mutex);
    if (!exports) {
        return;
    }

    size_t cap = 0;
    size_t count = 0;
    char **names = NULL;
    for (struct exportnode *cur = exports; cur != NULL; cur = cur->ex_next) {
        if (!cur->ex_dir || cur->ex_dir[0] == '\0') {
            continue;
        }
        char *norm = cnfs_normalize_abs_path(cur->ex_dir);
        int dup = 0;
        for (size_t i = 0; i < count; i++) {
            if (strcmp(names[i], norm) == 0) {
                dup = 1;
                break;
            }
        }
        if (!dup) {
            csmb_internal_string_list_append(&names, &count, &cap, norm);
        }
        free(norm);
    }
    mount_free_export_list(exports);

    if (count == 0) {
        csmb_internal_free_string_array(names, count);
        return;
    }

    pthread_mutex_lock(&g_cnfs_mutex);
    size_t slot = 0;
    int found = 0;
    for (size_t i = 0; i < CNFS_EXPORT_CACHE_CAP; i++) {
        if (g_export_cache[i].host && strcmp(g_export_cache[i].host, host) == 0) {
            slot = i;
            found = 1;
            break;
        }
    }
    if (!found) {
        for (size_t i = 0; i < CNFS_EXPORT_CACHE_CAP; i++) {
            if (!g_export_cache[i].host) {
                slot = i;
                found = 1;
                break;
            }
        }
    }
    if (!found) {
        time_t oldest = g_export_cache[0].fetched_at;
        slot = 0;
        for (size_t i = 1; i < CNFS_EXPORT_CACHE_CAP; i++) {
            if (g_export_cache[i].fetched_at < oldest) {
                oldest = g_export_cache[i].fetched_at;
                slot = i;
            }
        }
    }
    free(g_export_cache[slot].host);
    csmb_internal_free_string_array(g_export_cache[slot].exports, g_export_cache[slot].count);
    g_export_cache[slot].host = strdup(host);
    g_export_cache[slot].exports = csmb_internal_copy_string_array(names, count);
    g_export_cache[slot].count = count;
    g_export_cache[slot].fetched_at = time(NULL);
    pthread_mutex_unlock(&g_cnfs_mutex);

    *out_exports = names;
    *out_count = count;
}

csmb_error_code_t cnfs_list_exports(
    const char *host,
    csmb_share_list_t *out_exports,
    char **out_error_message
) {
    csmb_internal_init_error(out_error_message);
    if (!out_exports) {
        return CSMB_ERR_CONNECTION;
    }
    out_exports->names = NULL;
    out_exports->count = 0;

    char **cached_names = NULL;
    size_t cached_count = 0;
    cnfs_get_exports_cached(host, 0, &cached_names, &cached_count);
    if (cached_names && cached_count > 0) {
        out_exports->names = cached_names;
        out_exports->count = cached_count;
        return CSMB_OK;
    }
    csmb_internal_free_string_array(cached_names, cached_count);

    /* Fallback to NFSv4 pseudo-root "/" */
    struct nfs_context *nfs = cnfs_create_context(NFS_V4);
    if (!nfs) {
        cnfs_set_error(out_error_message, "Failed to initialize NFS context");
        return CSMB_ERR_CONNECTION;
    }
    pthread_mutex_lock(&g_cnfs_mount_mutex);
    int rc = nfs_mount(nfs, host, "/");
    pthread_mutex_unlock(&g_cnfs_mount_mutex);
    if (rc < 0) {
        csmb_error_code_t code = cnfs_classify_error(nfs, rc, 1);
        cnfs_set_error(out_error_message, nfs_get_error(nfs));
        nfs_destroy_context(nfs);
        return code;
    }
    struct nfsdir *dir = NULL;
    rc = nfs_opendir(nfs, "/", &dir);
    if (rc < 0 || !dir) {
        csmb_error_code_t code = cnfs_classify_error(nfs, rc, 1);
        cnfs_set_error(out_error_message, nfs_get_error(nfs));
        nfs_umount(nfs);
        nfs_destroy_context(nfs);
        return code;
    }

    size_t cap = 0;
    size_t count = 0;
    char **names = NULL;
    struct nfsdirent *ent = NULL;
    while ((ent = nfs_readdir(nfs, dir)) != NULL) {
        if (!ent->name || ent->name[0] == '.' || ent->type != NF3DIR) {
            continue;
        }
        size_t nlen = strlen(ent->name) + 2;
        char *export_path = (char *)malloc(nlen);
        if (!export_path) {
            continue;
        }
        snprintf(export_path, nlen, "/%s", ent->name);
        csmb_internal_string_list_append(&names, &count, &cap, export_path);
        free(export_path);
    }
    nfs_closedir(nfs, dir);
    nfs_umount(nfs);
    nfs_destroy_context(nfs);

    out_exports->names = names;
    out_exports->count = count;
    return CSMB_OK;
}

static void cnfs_resolve_export_and_subpath(
    const char *host,
    const char *abs_path,
    int force_refresh_exports,
    char **out_mount_export,
    char **out_subpath
) {
    char **exports = NULL;
    size_t export_count = 0;
    cnfs_get_exports_cached(host, force_refresh_exports, &exports, &export_count);

    char *best_export = NULL;
    for (size_t i = 0; i < export_count; i++) {
        const char *exp = exports[i];
        if (!exp || exp[0] == '\0') {
            continue;
        }
        size_t exp_len = strlen(exp);
        int matches = 0;
        if (strcmp(exp, "/") == 0) {
            matches = 1;
        } else if (strcmp(abs_path, exp) == 0) {
            matches = 1;
        } else if (strncmp(abs_path, exp, exp_len) == 0 && abs_path[exp_len] == '/') {
            matches = 1;
        }
        if (matches && (!best_export || exp_len > strlen(best_export))) {
            free(best_export);
            best_export = strdup(exp);
        }
    }
    csmb_internal_free_string_array(exports, export_count);

    const char *mount_export = best_export ? best_export : abs_path;
    const char *sub = "/";
    if (best_export) {
        if (strcmp(best_export, "/") == 0) {
            sub = abs_path;
        } else {
            const char *rem = abs_path + strlen(best_export);
            sub = (*rem == '\0') ? "/" : rem;
        }
    }
    *out_mount_export = strdup(mount_export);
    *out_subpath = strdup(sub);
    free(best_export);
}

static csmb_error_code_t cnfs_acquire_mount_for_abs_path(
    const char *host,
    const char *abs_path,
    int force_fresh,
    cnfs_mount_handle_t *out_handle,
    char **out_error_message
) {
    memset(out_handle, 0, sizeof(*out_handle));

    char *mount_export = NULL;
    char *sub = NULL;
    cnfs_resolve_export_and_subpath(host, abs_path, 0, &mount_export, &sub);

    if (!force_fresh) {
        time_t now = time(NULL);
        struct nfs_context *expired_nfs[CNFS_MOUNT_POOL_CAP] = {0};
        size_t expired_count = 0;
        pthread_mutex_lock(&g_cnfs_mutex);
        for (size_t i = 0; i < CNFS_MOUNT_POOL_CAP; i++) {
            if (!g_mount_pool[i].nfs) continue;
            if ((now - g_mount_pool[i].last_used) >= CNFS_MOUNT_POOL_TTL) {
                expired_nfs[expired_count++] = g_mount_pool[i].nfs;
                free(g_mount_pool[i].host);
                free(g_mount_pool[i].mount_export);
                memset(&g_mount_pool[i], 0, sizeof(g_mount_pool[i]));
                continue;
            }
            if (!g_mount_pool[i].host || strcmp(g_mount_pool[i].host, host) != 0 ||
                !g_mount_pool[i].mount_export) {
                continue;
            }
            int exact_match = (strcmp(g_mount_pool[i].mount_export, mount_export) == 0);
            int v4_root_match = (g_mount_pool[i].version == NFS_V4 &&
                                 strcmp(g_mount_pool[i].mount_export, "/") == 0);
            if (exact_match || v4_root_match) {
                out_handle->nfs = g_mount_pool[i].nfs;
                out_handle->host = g_mount_pool[i].host;
                out_handle->mount_export = g_mount_pool[i].mount_export;
                out_handle->subpath = v4_root_match ? strdup(abs_path) : sub;
                out_handle->version = g_mount_pool[i].version;
                out_handle->was_reused = 1;
                memset(&g_mount_pool[i], 0, sizeof(g_mount_pool[i]));
                pthread_mutex_unlock(&g_cnfs_mutex);
                for (size_t e = 0; e < expired_count; e++) {
                    nfs_umount(expired_nfs[e]);
                    nfs_destroy_context(expired_nfs[e]);
                }
                if (v4_root_match) free(sub);
                free(mount_export);
                return CSMB_OK;
            }
        }
        pthread_mutex_unlock(&g_cnfs_mutex);
        for (size_t e = 0; e < expired_count; e++) {
            nfs_umount(expired_nfs[e]);
            nfs_destroy_context(expired_nfs[e]);
        }
    }

    struct nfs_context *nfs3 = cnfs_create_context(NFS_V3);
    if (nfs3) {
        pthread_mutex_lock(&g_cnfs_mount_mutex);
        int rc3 = nfs_mount(nfs3, host, mount_export);
        pthread_mutex_unlock(&g_cnfs_mount_mutex);
        if (rc3 == 0) {
            out_handle->nfs = nfs3;
            out_handle->host = strdup(host);
            out_handle->mount_export = mount_export;
            out_handle->subpath = sub;
            out_handle->version = NFS_V3;
            out_handle->was_reused = 0;
            return CSMB_OK;
        }
        csmb_error_code_t err3 = cnfs_classify_error(nfs3, rc3, 1);
        char *msg3 = strdup(nfs_get_error(nfs3) ? nfs_get_error(nfs3) : "NFS mount failed");
        nfs_destroy_context(nfs3);

        struct nfs_context *nfs4 = cnfs_create_context(NFS_V4);
        if (nfs4) {
            pthread_mutex_lock(&g_cnfs_mount_mutex);
            int rc4 = nfs_mount(nfs4, host, "/");
            pthread_mutex_unlock(&g_cnfs_mount_mutex);
            if (rc4 == 0) {
                free(sub);
                free(mount_export);
                free(msg3);
                out_handle->nfs = nfs4;
                out_handle->host = strdup(host);
                out_handle->mount_export = strdup("/");
                out_handle->subpath = strdup(abs_path);
                out_handle->version = NFS_V4;
                out_handle->was_reused = 0;
                return CSMB_OK;
            }
            nfs_destroy_context(nfs4);
        }

        free(sub);
        free(mount_export);
        cnfs_set_error(out_error_message, msg3);
        free(msg3);
        return err3;
    }

    free(sub);
    free(mount_export);
    cnfs_set_error(out_error_message, "Failed to initialize NFS context");
    return CSMB_ERR_CONNECTION;
}

static void cnfs_release_mount(cnfs_mount_handle_t *handle, int discard) {
    if (!handle) {
        return;
    }
    free(handle->subpath);
    handle->subpath = NULL;

    if (!handle->nfs) {
        free(handle->host);
        free(handle->mount_export);
        memset(handle, 0, sizeof(*handle));
        return;
    }

    if (discard) {
        nfs_umount(handle->nfs);
        nfs_destroy_context(handle->nfs);
        free(handle->host);
        free(handle->mount_export);
        memset(handle, 0, sizeof(*handle));
        return;
    }

    struct nfs_context *evicted_nfs = NULL;
    char *evicted_host = NULL;
    char *evicted_export = NULL;

    pthread_mutex_lock(&g_cnfs_mutex);
    size_t slot = 0;
    int found = 0;
    for (size_t i = 0; i < CNFS_MOUNT_POOL_CAP; i++) {
        if (!g_mount_pool[i].nfs) {
            slot = i;
            found = 1;
            break;
        }
    }
    if (!found) {
        time_t oldest = g_mount_pool[0].last_used;
        slot = 0;
        for (size_t i = 1; i < CNFS_MOUNT_POOL_CAP; i++) {
            if (g_mount_pool[i].last_used < oldest) {
                oldest = g_mount_pool[i].last_used;
                slot = i;
            }
        }
        evicted_nfs = g_mount_pool[slot].nfs;
        evicted_host = g_mount_pool[slot].host;
        evicted_export = g_mount_pool[slot].mount_export;
    }
    g_mount_pool[slot].nfs = handle->nfs;
    g_mount_pool[slot].host = handle->host;
    g_mount_pool[slot].mount_export = handle->mount_export;
    g_mount_pool[slot].version = handle->version;
    g_mount_pool[slot].last_used = time(NULL);
    pthread_mutex_unlock(&g_cnfs_mutex);

    if (evicted_nfs) {
        nfs_umount(evicted_nfs);
        nfs_destroy_context(evicted_nfs);
        free(evicted_host);
        free(evicted_export);
    }
    memset(handle, 0, sizeof(*handle));
}

csmb_error_code_t cnfs_stat(
    const char *host,
    const char *rel_path,
    int *out_is_directory,
    uint64_t *out_size_bytes,
    int64_t *out_modified_at_epoch,
    char **out_error_message
) {
    csmb_internal_init_error(out_error_message);
    if (out_is_directory) *out_is_directory = 0;
    if (out_size_bytes) *out_size_bytes = 0;
    if (out_modified_at_epoch) *out_modified_at_epoch = 0;

    char *abs_path = cnfs_normalize_abs_path(rel_path);
    if (strcmp(abs_path, "/") == 0) {
        free(abs_path);
        if (out_is_directory) *out_is_directory = 1;
        return CSMB_OK;
    }

    /* Check if abs_path is a virtual parent prefix of an exported path */
    char **exports = NULL;
    size_t export_count = 0;
    cnfs_get_exports_cached(host, 0, &exports, &export_count);
    size_t abs_len = strlen(abs_path);
    int is_virtual_prefix = 0;
    for (size_t i = 0; i < export_count; i++) {
        const char *exp = exports[i];
        if (!exp) continue;
        if (strncmp(exp, abs_path, abs_len) == 0 && exp[abs_len] == '/') {
            is_virtual_prefix = 1;
            break;
        }
    }
    csmb_internal_free_string_array(exports, export_count);

    cnfs_mount_handle_t handle;
    csmb_error_code_t mcode = cnfs_acquire_mount_for_abs_path(host, abs_path, 0, &handle, out_error_message);
    if (mcode != CSMB_OK) {
        free(abs_path);
        if (is_virtual_prefix) {
            csmb_internal_clear_error(out_error_message);
            if (out_is_directory) *out_is_directory = 1;
            return CSMB_OK;
        }
        return mcode;
    }

    struct nfs_stat_64 st;
    memset(&st, 0, sizeof(st));
    int rc = nfs_stat64(handle.nfs, handle.subpath, &st);
    if (rc < 0 && handle.was_reused && cnfs_classify_error(handle.nfs, rc, 0) == CSMB_ERR_CONNECTION) {
        cnfs_release_mount(&handle, 1);
        csmb_internal_clear_error(out_error_message);
        mcode = cnfs_acquire_mount_for_abs_path(host, abs_path, 1, &handle, out_error_message);
        if (mcode != CSMB_OK) {
            free(abs_path);
            return mcode;
        }
        memset(&st, 0, sizeof(st));
        rc = nfs_stat64(handle.nfs, handle.subpath, &st);
    }
    free(abs_path);
    if (rc < 0) {
        csmb_error_code_t code = cnfs_classify_error(handle.nfs, rc, 0);
        cnfs_set_error(out_error_message, nfs_get_error(handle.nfs));
        cnfs_release_mount(&handle, code == CSMB_ERR_CONNECTION ? 1 : 0);
        return code;
    }

    if (out_is_directory) *out_is_directory = S_ISDIR(st.nfs_mode) ? 1 : 0;
    if (out_size_bytes) *out_size_bytes = st.nfs_size;
    if (out_modified_at_epoch) *out_modified_at_epoch = (int64_t)st.nfs_mtime;

    cnfs_release_mount(&handle, 0);
    return CSMB_OK;
}

csmb_error_code_t cnfs_list_directory(
    const char *host,
    const char *rel_path,
    csmb_dir_list_t *out_list,
    char **out_error_message
) {
    csmb_internal_init_error(out_error_message);
    if (!out_list) {
        return CSMB_ERR_CONNECTION;
    }
    out_list->entries = NULL;
    out_list->count = 0;

    char *abs_path = cnfs_normalize_abs_path(rel_path);

    /* Synthesize virtual intermediate directories above deeper exports if not directly inside an export */
    char **exports = NULL;
    size_t export_count = 0;
    cnfs_get_exports_cached(host, 0, &exports, &export_count);
    if (export_count > 0) {
        int inside_export = 0;
        for (size_t i = 0; i < export_count; i++) {
            const char *exp = exports[i];
            if (!exp) continue;
            size_t elen = strlen(exp);
            if (strcmp(exp, "/") == 0 || strcmp(abs_path, exp) == 0 ||
                (strncmp(abs_path, exp, elen) == 0 && abs_path[elen] == '/')) {
                inside_export = 1;
                break;
            }
        }
        if (!inside_export) {
            size_t abs_len = strlen(abs_path);
            size_t cap = 0;
            csmb_dir_list_t virtual_list = { NULL, 0 };
            for (size_t i = 0; i < export_count; i++) {
                const char *exp = exports[i];
                if (!exp) continue;
                const char *rem = NULL;
                if (strcmp(abs_path, "/") == 0 && exp[0] == '/' && exp[1] != '\0') {
                    rem = exp + 1;
                } else if (strncmp(exp, abs_path, abs_len) == 0 && exp[abs_len] == '/') {
                    rem = exp + abs_len + 1;
                }
                if (rem && *rem) {
                    const char *slash = strchr(rem, '/');
                    size_t seg_len = slash ? (size_t)(slash - rem) : strlen(rem);
                    char *seg = strndup(rem, seg_len);
                    if (!seg) {
                        continue;
                    }
                    int dup = 0;
                    for (size_t j = 0; j < virtual_list.count; j++) {
                        if (strcmp(virtual_list.entries[j].name, seg) == 0) {
                            dup = 1;
                            break;
                        }
                    }
                    if (!dup) {
                        csmb_internal_dir_list_append(&virtual_list, &cap, seg, 1, 0, 0);
                    }
                    free(seg);
                }
            }
            csmb_internal_free_string_array(exports, export_count);
            if (virtual_list.count > 0) {
                free(abs_path);
                *out_list = virtual_list;
                return CSMB_OK;
            }
            csmb_internal_free_dir_list(&virtual_list);
        } else {
            csmb_internal_free_string_array(exports, export_count);
        }
    }

    cnfs_mount_handle_t handle;
    csmb_error_code_t mcode = cnfs_acquire_mount_for_abs_path(host, abs_path, 0, &handle, out_error_message);
    if (mcode != CSMB_OK) {
        free(abs_path);
        return mcode;
    }

    for (int attempt = 0; attempt < 2; attempt++) {
        if (strcmp(handle.subpath, "/") != 0) {
            struct nfs_stat_64 st;
            memset(&st, 0, sizeof(st));
            int st_rc = nfs_stat64(handle.nfs, handle.subpath, &st);
            if (st_rc < 0) {
                csmb_error_code_t code = cnfs_classify_error(handle.nfs, st_rc, 0);
                if (code == CSMB_ERR_CONNECTION && handle.was_reused && attempt == 0) {
                    cnfs_release_mount(&handle, 1);
                    csmb_internal_clear_error(out_error_message);
                    mcode = cnfs_acquire_mount_for_abs_path(host, abs_path, 1, &handle, out_error_message);
                    if (mcode != CSMB_OK) {
                        free(abs_path);
                        return mcode;
                    }
                    continue;
                }
                cnfs_set_error(out_error_message, nfs_get_error(handle.nfs));
                cnfs_release_mount(&handle, code == CSMB_ERR_CONNECTION ? 1 : 0);
                free(abs_path);
                return code;
            }
            if (!S_ISDIR(st.nfs_mode)) {
                cnfs_set_error(out_error_message, "Target NFS path is not a directory");
                cnfs_release_mount(&handle, 0);
                free(abs_path);
                return CSMB_ERR_NOT_DIR;
            }
        }

        struct nfsdir *dir = NULL;
        int rc = nfs_opendir(handle.nfs, handle.subpath, &dir);
        if (rc < 0 || !dir) {
            csmb_error_code_t code = cnfs_classify_error(handle.nfs, rc, 0);
            if (code == CSMB_ERR_CONNECTION && handle.was_reused && attempt == 0) {
                cnfs_release_mount(&handle, 1);
                csmb_internal_clear_error(out_error_message);
                mcode = cnfs_acquire_mount_for_abs_path(host, abs_path, 1, &handle, out_error_message);
                if (mcode != CSMB_OK) {
                    free(abs_path);
                    return mcode;
                }
                continue;
            }
            cnfs_set_error(out_error_message, nfs_get_error(handle.nfs));
            cnfs_release_mount(&handle, code == CSMB_ERR_CONNECTION ? 1 : 0);
            free(abs_path);
            return code;
        }
        free(abs_path);

        size_t cap = 0;
        struct nfsdirent *ent = NULL;
        while ((ent = nfs_readdir(handle.nfs, dir)) != NULL) {
            if (!csmb_internal_dir_list_append(
                    out_list,
                    &cap,
                    ent->name,
                    (ent->type == NF3DIR || S_ISDIR(ent->mode)) ? 1 : 0,
                    ent->size,
                    (int64_t)ent->mtime.tv_sec)) {
                nfs_closedir(handle.nfs, dir);
                cnfs_release_mount(&handle, 0);
                csmb_internal_free_dir_list(out_list);
                cnfs_set_error(out_error_message, "Out of memory");
                return CSMB_ERR_CONNECTION;
            }
        }

        nfs_closedir(handle.nfs, dir);
        cnfs_release_mount(&handle, 0);
        return CSMB_OK;
    }

    free(abs_path);
    cnfs_release_mount(&handle, 1);
    return CSMB_ERR_CONNECTION;
}

csmb_error_code_t cnfs_read_file_range(
    const char *host,
    const char *rel_path,
    uint64_t offset,
    uint64_t max_length,
    uint8_t **out_buffer,
    size_t *out_bytes_read,
    uint64_t *out_total_size,
    char **out_error_message
) {
    csmb_internal_init_error(out_error_message);
    if (out_buffer) *out_buffer = NULL;
    if (out_bytes_read) *out_bytes_read = 0;
    if (out_total_size) *out_total_size = 0;

    char *abs_path = cnfs_normalize_abs_path(rel_path);
    cnfs_mount_handle_t handle;
    csmb_error_code_t mcode = cnfs_acquire_mount_for_abs_path(host, abs_path, 0, &handle, out_error_message);
    if (mcode != CSMB_OK) {
        free(abs_path);
        return mcode;
    }

    struct nfsfh *fh = NULL;
    int rc = nfs_open(handle.nfs, handle.subpath, O_RDONLY, &fh);
    if ((rc < 0 || !fh) && handle.was_reused &&
        cnfs_classify_error(handle.nfs, rc, 0) == CSMB_ERR_CONNECTION) {
        cnfs_release_mount(&handle, 1);
        csmb_internal_clear_error(out_error_message);
        mcode = cnfs_acquire_mount_for_abs_path(host, abs_path, 1, &handle, out_error_message);
        if (mcode != CSMB_OK) {
            free(abs_path);
            return mcode;
        }
        rc = nfs_open(handle.nfs, handle.subpath, O_RDONLY, &fh);
    }
    free(abs_path);
    if (rc < 0 || !fh) {
        csmb_error_code_t code = cnfs_classify_error(handle.nfs, rc, 0);
        cnfs_set_error(out_error_message, nfs_get_error(handle.nfs));
        cnfs_release_mount(&handle, code == CSMB_ERR_CONNECTION ? 1 : 0);
        return code;
    }

    struct nfs_stat_64 st;
    memset(&st, 0, sizeof(st));
    rc = nfs_fstat64(handle.nfs, fh, &st);
    if (rc < 0) {
        csmb_error_code_t code = cnfs_classify_error(handle.nfs, rc, 0);
        cnfs_set_error(out_error_message, nfs_get_error(handle.nfs));
        nfs_close(handle.nfs, fh);
        cnfs_release_mount(&handle, code == CSMB_ERR_CONNECTION ? 1 : 0);
        return code;
    }

    uint64_t total_size = st.nfs_size;
    if (out_total_size) {
        *out_total_size = total_size;
    }

    uint64_t to_read = out_buffer
        ? csmb_internal_clamped_read_length(total_size, offset, max_length)
        : 0;
    if (to_read == 0) {
        nfs_close(handle.nfs, fh);
        cnfs_release_mount(&handle, 0);
        return CSMB_OK;
    }

    uint8_t *buffer = (uint8_t *)malloc((size_t)to_read);
    if (!buffer) {
        nfs_close(handle.nfs, fh);
        cnfs_release_mount(&handle, 0);
        cnfs_set_error(out_error_message, "Out of memory");
        return CSMB_ERR_CONNECTION;
    }

    size_t max_chunk = csmb_internal_clamp_chunk_size(nfs_get_readmax(handle.nfs), 524288, 262144);

    size_t total_read = 0;
    while (total_read < (size_t)to_read) {
        size_t remaining = (size_t)to_read - total_read;
        size_t chunk = csmb_internal_min_u64_size((uint64_t)remaining, max_chunk);
        int n = nfs_pread(handle.nfs, fh, buffer + total_read, chunk, offset + (uint64_t)total_read);
        if (n < 0) {
            csmb_error_code_t code = cnfs_classify_error(handle.nfs, n, 0);
            cnfs_set_error(out_error_message, nfs_get_error(handle.nfs));
            free(buffer);
            nfs_close(handle.nfs, fh);
            cnfs_release_mount(&handle, code == CSMB_ERR_CONNECTION ? 1 : 0);
            return code;
        }
        if (n == 0) {
            break;
        }
        total_read += (size_t)n;
    }

    nfs_close(handle.nfs, fh);
    cnfs_release_mount(&handle, 0);

    *out_buffer = buffer;
    if (out_bytes_read) {
        *out_bytes_read = total_read;
    }
    return CSMB_OK;
}

csmb_error_code_t cnfs_stream_file_range(
    const char *host,
    const char *rel_path,
    uint64_t offset,
    uint64_t max_length,
    csmb_stream_write_fn write_fn,
    void *user_data,
    char **out_error_message
) {
    csmb_internal_init_error(out_error_message);
    if (max_length == 0 || !write_fn) {
        return CSMB_OK;
    }

    char *abs_path = cnfs_normalize_abs_path(rel_path);
    cnfs_mount_handle_t handle;
    csmb_error_code_t mcode = cnfs_acquire_mount_for_abs_path(host, abs_path, 0, &handle, out_error_message);
    if (mcode != CSMB_OK) {
        free(abs_path);
        return mcode;
    }

    struct nfsfh *fh = NULL;
    int rc = nfs_open(handle.nfs, handle.subpath, O_RDONLY, &fh);
    if ((rc < 0 || !fh) && handle.was_reused &&
        cnfs_classify_error(handle.nfs, rc, 0) == CSMB_ERR_CONNECTION) {
        cnfs_release_mount(&handle, 1);
        csmb_internal_clear_error(out_error_message);
        mcode = cnfs_acquire_mount_for_abs_path(host, abs_path, 1, &handle, out_error_message);
        if (mcode != CSMB_OK) {
            free(abs_path);
            return mcode;
        }
        rc = nfs_open(handle.nfs, handle.subpath, O_RDONLY, &fh);
    }
    free(abs_path);

    if (rc < 0 || !fh) {
        csmb_error_code_t code = cnfs_classify_error(handle.nfs, rc, 0);
        cnfs_set_error(out_error_message, nfs_get_error(handle.nfs));
        cnfs_release_mount(&handle, code == CSMB_ERR_CONNECTION ? 1 : 0);
        return code;
    }

    size_t max_chunk = csmb_internal_clamp_chunk_size(
        nfs_get_readmax(handle.nfs),
        524288,
        262144
    );
    uint8_t *buffer = (uint8_t *)malloc(max_chunk);
    if (!buffer) {
        nfs_close(handle.nfs, fh);
        cnfs_release_mount(&handle, 0);
        cnfs_set_error(out_error_message, "Out of memory");
        return CSMB_ERR_CONNECTION;
    }

    uint64_t current_offset = offset;
    uint64_t remaining = max_length;
    int discard_mount = 0;
    csmb_error_code_t result_code = CSMB_OK;

    while (remaining > 0) {
        size_t chunk = csmb_internal_min_u64_size(remaining, max_chunk);
        int n = nfs_pread(handle.nfs, fh, buffer, chunk, current_offset);
        if (n < 0) {
            result_code = cnfs_classify_error(handle.nfs, n, 0);
            cnfs_set_error(out_error_message, nfs_get_error(handle.nfs));
            discard_mount = 1;
            break;
        }
        if (n == 0) {
            break;
        }
        if (!write_fn(buffer, (size_t)n, user_data)) {
            break;
        }
        current_offset += (uint64_t)n;
        remaining -= (uint64_t)n;
    }

    free(buffer);
    nfs_close(handle.nfs, fh);
    cnfs_release_mount(&handle, discard_mount);
    return result_code;
}

csmb_error_code_t cnfs_rename(
    const char *host,
    const char *old_rel_path,
    const char *new_rel_path,
    char **out_error_message
) {
    csmb_internal_init_error(out_error_message);
    char *old_abs = cnfs_normalize_abs_path(old_rel_path);
    char *new_abs = cnfs_normalize_abs_path(new_rel_path);

    cnfs_mount_handle_t handle;
    csmb_error_code_t mcode = cnfs_acquire_mount_for_abs_path(host, old_abs, 0, &handle, out_error_message);
    if (mcode != CSMB_OK) {
        free(old_abs);
        free(new_abs);
        return mcode;
    }

    int rc = 0;
    csmb_error_code_t code = CSMB_OK;
    for (int attempt = 0; attempt < 2; attempt++) {
        size_t export_prefix_len = strlen(old_abs) - (strcmp(handle.subpath, "/") == 0 ? 0 : strlen(handle.subpath));
        const char *new_sub = new_abs;
        if (export_prefix_len > 0 && strncmp(old_abs, new_abs, export_prefix_len) == 0) {
            new_sub = new_abs + export_prefix_len;
            if (*new_sub == '\0') new_sub = "/";
        }

        rc = nfs_rename(handle.nfs, handle.subpath, new_sub);
        code = (rc == 0) ? CSMB_OK : cnfs_classify_error(handle.nfs, rc, 0);
        if (code == CSMB_ERR_CONNECTION && handle.was_reused && attempt == 0) {
            cnfs_release_mount(&handle, 1);
            csmb_internal_clear_error(out_error_message);
            mcode = cnfs_acquire_mount_for_abs_path(host, old_abs, 1, &handle, out_error_message);
            if (mcode != CSMB_OK) {
                free(old_abs);
                free(new_abs);
                return mcode;
            }
            continue;
        }
        break;
    }
    if (rc < 0) {
        cnfs_set_error(out_error_message, nfs_get_error(handle.nfs));
    }

    free(old_abs);
    free(new_abs);
    cnfs_release_mount(&handle, code == CSMB_ERR_CONNECTION ? 1 : 0);
    return code;
}
