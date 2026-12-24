#include "CSensors.h"
#include <fcntl.h>
#include <fts.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <unistd.h>

// getattrlistbulk returns the names, types and sizes of many entries per call, where fts or
// FileManager needs a call per file. Caches hold hundreds of thousands of small files, so
// this is most of the scan's cost.

typedef struct {
    uint32_t length;
    attribute_set_t returned;
    // Then, in this order and only if returned: name, type, allocated size.
} __attribute__((packed)) entry_t;

enum { BUFFER = 64 * 1024 };

// Takes ownership of fd.
static uint64_t walk(int fd, const volatile int32_t *cancel) {
    struct attrlist want = {
        .bitmapcount = ATTR_BIT_MAP_COUNT,
        .commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_NAME | ATTR_CMN_OBJTYPE,
        .fileattr = ATTR_FILE_ALLOCSIZE,
    };
    uint64_t total = 0;
    char *buffer = malloc(BUFFER);
    int count;
    while (buffer && !*cancel && (count = getattrlistbulk(fd, &want, buffer, BUFFER, 0)) > 0) {
        char *p = buffer;
        for (int i = 0; i < count && !*cancel; i++) {
            entry_t e;
            memcpy(&e, p, sizeof e);
            char *field = p + sizeof e;
            const char *name = NULL;
            fsobj_type_t type = VNON;
            if (e.returned.commonattr & ATTR_CMN_NAME) {
                attrreference_t ref;
                memcpy(&ref, field, sizeof ref);
                name = field + ref.attr_dataoffset;
                field += sizeof ref;
            }
            if (e.returned.commonattr & ATTR_CMN_OBJTYPE) {
                memcpy(&type, field, sizeof type);
                field += sizeof type;
            }
            if (type == VDIR && name) {
                int sub = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
                if (sub >= 0) total += walk(sub, cancel);
            } else if (e.returned.fileattr & ATTR_FILE_ALLOCSIZE) {
                off_t size;
                memcpy(&size, field, sizeof size);
                total += (uint64_t)size;
            }
            p += e.length;
        }
    }
    free(buffer);
    close(fd);
    return total;
}

uint64_t disk_folder_size(const char *path, const volatile int32_t *cancel) {
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    return fd < 0 ? 0 : walk(fd, cancel);
}

void disk_empty_folder(const char *path) {
    char *const roots[] = {(char *)path, NULL};
    FTS *tree = fts_open(roots, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, NULL);
    if (!tree) return;
    FTSENT *e;
    while ((e = fts_read(tree))) {
        switch (e->fts_info) {
        case FTS_D:
            // Go's module cache is read-only, and a read-only folder cannot be emptied.
            if ((e->fts_statp->st_mode & S_IRWXU) != S_IRWXU) chmod(e->fts_accpath, e->fts_statp->st_mode | S_IRWXU);
            break;
        case FTS_DP:
            if (e->fts_level > 0) rmdir(e->fts_accpath);
            break;
        case FTS_DNR: case FTS_ERR: case FTS_DC:
            break;
        default:
            if (e->fts_level > 0) unlink(e->fts_accpath);
        }
    }
    fts_close(tree);
}
