#ifndef CUESEEKER_CSMBINTERNAL_H
#define CUESEEKER_CSMBINTERNAL_H

#include "CSMBClient.h"

#include <stddef.h>
#include <stdint.h>

#if defined(__GNUC__) || defined(__clang__)
#define CSMB_INTERNAL_VISIBILITY __attribute__((visibility("hidden")))
#else
#define CSMB_INTERNAL_VISIBILITY
#endif

#ifdef __cplusplus
extern "C" {
#endif

CSMB_INTERNAL_VISIBILITY char *csmb_internal_strdup(const char *str);

CSMB_INTERNAL_VISIBILITY void csmb_internal_init_error(char **out_error_message);
CSMB_INTERNAL_VISIBILITY void csmb_internal_clear_error(char **out_error_message);
CSMB_INTERNAL_VISIBILITY void csmb_internal_set_error(
    char **out_error_message,
    const char *msg,
    const char *fallback_msg
);

CSMB_INTERNAL_VISIBILITY const char *csmb_internal_trim_leading_slashes(const char *path);

CSMB_INTERNAL_VISIBILITY void csmb_internal_free_string_array(char **items, size_t count);
CSMB_INTERNAL_VISIBILITY char **csmb_internal_copy_string_array(
    char * const *items,
    size_t count
);
CSMB_INTERNAL_VISIBILITY int csmb_internal_string_list_append(
    char ***items,
    size_t *count,
    size_t *capacity,
    const char *value
);

CSMB_INTERNAL_VISIBILITY int csmb_internal_dir_list_append(
    csmb_dir_list_t *list,
    size_t *capacity,
    const char *name,
    int is_directory,
    uint64_t size_bytes,
    int64_t modified_at_epoch
);
CSMB_INTERNAL_VISIBILITY void csmb_internal_free_dir_list(csmb_dir_list_t *list);

CSMB_INTERNAL_VISIBILITY uint64_t csmb_internal_clamped_read_length(
    uint64_t total_size,
    uint64_t offset,
    uint64_t max_length
);
CSMB_INTERNAL_VISIBILITY size_t csmb_internal_clamp_chunk_size(
    size_t reported_max,
    size_t upper_bound,
    size_t fallback
);
CSMB_INTERNAL_VISIBILITY size_t csmb_internal_min_u64_size(
    uint64_t remaining,
    size_t max_chunk
);

#ifdef __cplusplus
}
#endif

#endif /* CUESEEKER_CSMBINTERNAL_H */
