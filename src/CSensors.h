#ifndef CSENSORS_H
#define CSENSORS_H
#include <stdint.h>
#include <stdbool.h>

/// Opens the AppleSMC connection. Safe to call repeatedly. False if unavailable.
bool smc_open(void);
void smc_close(void);

/// Reads a 4-character SMC key. False if the key is absent or of an unhandled type.
/// The ioctl struct this depends on must stay in C — Swift does not reproduce its layout.
bool smc_read(const char *key, double *out);

// The disk space a folder uses, in bytes. Does not follow links. Stops early, with a partial
// result, once *cancel is not 0.
uint64_t disk_folder_size(const char *path, const volatile int32_t *cancel);

// Deletes everything in a folder and keeps the folder. Does not follow links, and does
// nothing if the path is itself a link. Goes on past what it cannot delete.
void disk_empty_folder(const char *path);

#endif
