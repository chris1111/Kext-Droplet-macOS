/*
 *  kext-helper.c
 *  Kext-Droplet-macOS — privileged install helper (v1.2)
 *
 *  Created by chris1111 on 03/12/26.
 *
 *  Built automatically by the app target's "Compile kext-helper" script
 *  phase into "<App>.app/Contents/MacOS/kext-helper" (universal binary).
 *
 *  The app runs it as root through a SINGLE administrator-password prompt:
 *      osascript -e 'do shell script "<helper> <staged1> <staged2> \
 *          > <output.txt> 2>&1; exit 0" with prompt "..." \
 *          with administrator privileges'
 *
 *  It performs, fully in-process (no shell, no PATH, no external
 *  ditto/chown/chmod/touch binaries), for each staged kext:
 *      rm -rf  /Library/Extensions/<name>.kext       (replace old copy)
 *      copyfile <staged> -> /Library/Extensions/<name>.kext   (ditto equivalent)
 *      chown -R root:wheel /Library/Extensions/<name>.kext
 *      chmod -R 755        /Library/Extensions/<name>.kext
 *  and finally:
 *      touch /Library/Extensions/    (utimes — triggers the kext cache rebuild)
 *
 *  Output: bare markers, one per line, in a fixed order per kext:
 *      COPY_OK  | COPY_FAIL  [+ "COPY_ERR: <reason>"]
 *      CHOWN_OK | CHOWN_FAIL [+ "CHOWN_ERR: <reason>"]
 *      CHMOD_OK | CHMOD_FAIL [+ "CHMOD_ERR: <reason>"]
 *      finally TOUCH_OK | TOUCH_FAIL [+ "TOUCH_ERR: <reason>"]
 *  and it ALWAYS exits 0 so `do shell script` never throws.
 *
 *  Trust model: the app (which already validated the bundles and rejected
 *  Apple kexts) passes only its own staged temp paths; the helper writes
 *  only under the destination directory.
 *
 *  Env: KEXT_DROPLET_DEST overrides the destination directory (used by the
 *  offline test suite; the app never sets it).
 */

#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>
#include <unistd.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>

#ifdef __APPLE__
#include <copyfile.h>
#else
/* Linux test shim: emulate copyfile(src, dst, NULL, flags) with cp -a.
   Never compiled on macOS. */
#define COPYFILE_RECURSIVE 1
#define COPYFILE_ALL       2
static int copyfile(const char *from, const char *to, void *ctx, int flags)
{
    (void)ctx; (void)flags;
    char cmd[PATH_MAX * 2 + 32];
    snprintf(cmd, sizeof cmd, "cp -a -- '%s' '%s' 2>/dev/null", from, to);
    return system(cmd) == 0 ? 0 : -1;
}
#endif

static const char *last_component(const char *path)
{
    const char *p = strrchr(path, '/');
    return p ? p + 1 : path;
}

/* rm -rf in-process. ENOENT counts as success. */
static int rm_rf(const char *path)
{
    struct stat st;
    if (lstat(path, &st) != 0)
        return errno == ENOENT ? 0 : -1;
    if (S_ISDIR(st.st_mode)) {
        DIR *dir = opendir(path);
        if (!dir)
            return -1;
        int rc = 0;
        struct dirent *entry;
        while ((entry = readdir(dir)) != NULL) {
            if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, ".."))
                continue;
            char child[PATH_MAX + 256];
            snprintf(child, sizeof child, "%s/%s", path, entry->d_name);
            if (rm_rf(child) != 0)
                rc = -1;
        }
        closedir(dir);
        if (rmdir(path) != 0)
            rc = -1;
        return rc;
    }
    return unlink(path);
}

/* chown -R 0:0 (root:wheel). Records the first errno seen into *errout. */
static int chown_tree(const char *path, int *errout)
{
    struct stat st;
    if (lstat(path, &st) != 0) {
        if (*errout == 0) *errout = errno;
        return -1;
    }
    if (S_ISDIR(st.st_mode)) {
        DIR *dir = opendir(path);
        if (!dir) {
            if (*errout == 0) *errout = errno;
            return -1;
        }
        int rc = 0;
        struct dirent *entry;
        while ((entry = readdir(dir)) != NULL) {
            if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, ".."))
                continue;
            char child[PATH_MAX + 256];
            snprintf(child, sizeof child, "%s/%s", path, entry->d_name);
            if (chown_tree(child, errout) != 0)
                rc = -1;
        }
        closedir(dir);
        if (chown(path, 0, 0) != 0) {
            if (*errout == 0) *errout = errno;
            rc = -1;
        }
        return rc;
    }
    if (S_ISLNK(st.st_mode)) {
        if (lchown(path, 0, 0) != 0) {
            if (*errout == 0) *errout = errno;
            return -1;
        }
        return 0;
    }
    if (chown(path, 0, 0) != 0) {
        if (*errout == 0) *errout = errno;
        return -1;
    }
    return 0;
}

/* chmod -R 755 (symlinks are skipped, like the files they point at). */
static int chmod_tree(const char *path, int *errout)
{
    struct stat st;
    if (lstat(path, &st) != 0) {
        if (*errout == 0) *errout = errno;
        return -1;
    }
    if (S_ISLNK(st.st_mode))
        return 0;
    if (S_ISDIR(st.st_mode)) {
        DIR *dir = opendir(path);
        if (!dir) {
            if (*errout == 0) *errout = errno;
            return -1;
        }
        int rc = 0;
        struct dirent *entry;
        while ((entry = readdir(dir)) != NULL) {
            if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, ".."))
                continue;
            char child[PATH_MAX + 256];
            snprintf(child, sizeof child, "%s/%s", path, entry->d_name);
            if (chmod_tree(child, errout) != 0)
                rc = -1;
        }
        closedir(dir);
        if (chmod(path, 0755) != 0) {
            if (*errout == 0) *errout = errno;
            rc = -1;
        }
        return rc;
    }
    if (chmod(path, 0755) != 0) {
        if (*errout == 0) *errout = errno;
        return -1;
    }
    return 0;
}

int main(int argc, char **argv)
{
    const char *dest = getenv("KEXT_DROPLET_DEST");
    if (!dest || !*dest)
        dest = "/Library/Extensions";

    /* mkdir -p <dest> (parent /Library always exists on macOS). */
    if (mkdir(dest, 0755) != 0 && errno != EEXIST) {
        printf("TOUCH_FAIL\nTOUCH_ERR: mkdir %s: %s\n", dest, strerror(errno));
        fflush(stdout);
        return 0;
    }

    for (int i = 1; i < argc; i++) {
        const char *src = argv[i];
        const char *name = last_component(src);
        char dst[PATH_MAX + 256];
        snprintf(dst, sizeof dst, "%s/%s", dest, name);

        rm_rf(dst);

        if (copyfile(src, dst, NULL, COPYFILE_RECURSIVE | COPYFILE_ALL) == 0) {
            puts("COPY_OK");
        } else {
            printf("COPY_FAIL\nCOPY_ERR: copy '%s' -> '%s': %s\n",
                   src, dst, strerror(errno));
        }

        int errout = 0;
        if (chown_tree(dst, &errout) == 0) {
            puts("CHOWN_OK");
        } else {
            printf("CHOWN_FAIL\nCHOWN_ERR: chown -R root:wheel '%s': %s\n",
                   dst, errout ? strerror(errout) : "unknown error");
        }

        errout = 0;
        if (chmod_tree(dst, &errout) == 0) {
            puts("CHMOD_OK");
        } else {
            printf("CHMOD_FAIL\nCHMOD_ERR: chmod -R 755 '%s': %s\n",
                   dst, errout ? strerror(errout) : "unknown error");
        }
        fflush(stdout);
    }

    /* touch <dest>/ — the kext cache rebuild trigger (utimes = touch). */
    if (utimes(dest, NULL) == 0) {
        puts("TOUCH_OK");
    } else {
        printf("TOUCH_FAIL\nTOUCH_ERR: touch %s: %s\n", dest, strerror(errno));
    }
    fflush(stdout);
    return 0;
}
