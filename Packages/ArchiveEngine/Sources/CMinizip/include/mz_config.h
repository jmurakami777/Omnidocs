/* Settings for iOS. Replaces the file that CMake generates in the original project. */
#ifndef MZ_CONFIG_H
#define MZ_CONFIG_H

#ifndef HAVE_DIRENT_H
#define HAVE_DIRENT_H 1
#endif
#ifndef HAVE_INTTYPES_H
#define HAVE_INTTYPES_H 1
#endif
#ifndef HAVE_STDINT_H
#define HAVE_STDINT_H 1
#endif
#ifndef HAVE_PDIR
#define HAVE_PDIR 1
#endif
#ifndef HAVE_FSEEKO
#define HAVE_FSEEKO 1
#endif
#ifndef HAVE_SYMLINK
#define HAVE_SYMLINK 1
#endif
#ifndef HAVE_READLINK
#define HAVE_READLINK 1
#endif

#endif
