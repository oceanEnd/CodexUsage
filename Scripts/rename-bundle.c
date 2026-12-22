#include <stdio.h>
#include <string.h>

// Use the same reversible operation for installation and rollback.
int main(int argc, char **argv) {
    if (argc != 4) return 2;
    unsigned int mode;
    if (strcmp(argv[1], "create") == 0) mode = RENAME_EXCL;
    else if (strcmp(argv[1], "swap") == 0) mode = RENAME_SWAP;
    else return 2;
    if (renamex_np(argv[2], argv[3], mode | RENAME_NOFOLLOW_ANY) == 0) return 0;
    perror("Cannot atomically move application bundle");
    return 1;
}
