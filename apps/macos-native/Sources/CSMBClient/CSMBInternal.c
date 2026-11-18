#include "CSMBInternal.h"

#include <stdlib.h>
#include <string.h>

char *csmb_internal_strdup(const char *str) {
    return strdup(str ? str : "");
}

void csmb_internal_init_error(char **out_error_message) {
    if (out_error_message) {
        *out_error_message = NULL;
    }
}

void csmb_internal_clear_error(char **out_error_message) {
    if (out_error_message && *out_error_message) {
        free(*out_error_message);
        *out_error_message = NULL;
    }
}

void csmb_internal_set_error(
    char **out_error_message,
    const char *msg,
    const char *fallback_msg
) {
    if (!out_error_message) {
        return;
    }
    csmb_internal_clear_error(out_error_message);
    const char *effective = (msg && msg[0] != '\0') ? msg : (fallback_msg ? fallback_msg : "");
    *out_error_message = strdup(effective);
}

const char *csmb_internal_trim_leading_slashes(const char *path) {
    if (!path) {
        return "";
    }
    while (*path == '/') {
        path++;
    }
    return path;
}

void csmb_internal_free_string_array(char **items, size_t count) {
    if (!items) {
        return;
    }
    for (size_t i = 0; i < count; i++) {
        free(items[i]);
    }
    free(items);
}

char **csmb_internal_copy_string_array(char * const *items, size_t count) {
    if (!items || count == 0) {
        return NULL;
    }
    char **copy = (char **)calloc(count, sizeof(char *));
    if (!copy) {
        return NULL;
    }
    for (size_t i = 0; i < count; i++) {
        copy[i] = csmb_internal_strdup(items[i]);
        if (!copy[i]) {
            csmb_internal_free_string_array(copy, i);
            return NULL;
        }
    }
    return copy;
}

int csmb_internal_string_list_append(
    char ***items,
    size_t *count,
    size_t *capacity,
    const char *value
) {
    if (!items || !count || !capacity || !value) {
        return 0;
    }
    if (*count == *capacity) {
        size_t new_cap = (*capacity == 0) ? 16 : (*capacity * 2);
        char **grown = (char **)realloc(*items, new_cap * sizeof(char *));
        if (!grown) {
            return 0;
        }
        *items = grown;
        *capacity = new_cap;
    }
    char *copy = csmb_internal_strdup(value);
    if (!copy) {
        return 0;
    }
    (*items)[(*count)++] = copy;
    return 1;
}

int csmb_internal_dir_list_append(
    csmb_dir_list_t *list,
    size_t *capacity,
    const char *name,
    int is_directory,
    uint64_t size_bytes,
    int64_t modified_at_epoch
) {
    if (!list || !capacity) {
        return 0;
    }
    if (!name || name[0] == '\0' || strcmp(name, ".") == 0 || strcmp(name, "..") == 0) {
        return 1;
    }
    if (list->count == *capacity) {
        size_t new_cap = (*capacity == 0) ? 32 : (*capacity * 2);
        csmb_dir_entry_t *grown = (csmb_dir_entry_t *)realloc(
            list->entries,
            new_cap * sizeof(csmb_dir_entry_t)
        );
        if (!grown) {
            return 0;
        }
        list->entries = grown;
        *capacity = new_cap;
    }
    char *copy = strdup(name);
    if (!copy) {
        return 0;
    }
    list->entries[list->count].name = copy;
    list->entries[list->count].is_directory = is_directory;
    list->entries[list->count].size_bytes = size_bytes;
    list->entries[list->count].modified_at_epoch = modified_at_epoch;
    list->count++;
    return 1;
}

void csmb_internal_free_dir_list(csmb_dir_list_t *list) {
    if (!list) {
        return;
    }
    if (list->entries) {
        for (size_t i = 0; i < list->count; i++) {
            free(list->entries[i].name);
        }
        free(list->entries);
        list->entries = NULL;
    }
    list->count = 0;
}

uint64_t csmb_internal_clamped_read_length(
    uint64_t total_size,
    uint64_t offset,
    uint64_t max_length
) {
    if (max_length == 0 || offset >= total_size) {
        return 0;
    }
    uint64_t available = total_size - offset;
    uint64_t clamped = (max_length < available) ? max_length : available;
    if (clamped > (uint64_t)SIZE_MAX) {
        clamped = (uint64_t)SIZE_MAX;
    }
    return clamped;
}

size_t csmb_internal_clamp_chunk_size(
    size_t reported_max,
    size_t upper_bound,
    size_t fallback
) {
    if (reported_max == 0 || reported_max > upper_bound) {
        return fallback;
    }
    return reported_max;
}

size_t csmb_internal_min_u64_size(
    uint64_t remaining,
    size_t max_chunk
) {
    return (remaining < (uint64_t)max_chunk) ? (size_t)remaining : max_chunk;
}
