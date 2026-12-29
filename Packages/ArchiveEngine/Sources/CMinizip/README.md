Unchanged source files from https://github.com/zlib-ng/minizip-ng (licence: `LICENSE`).

Commit `e98091124cc1b03b8de7806553a765238e93772e` of 2026-12-25, not the release 4.2.2. That release does not check the authentication code of AES entries and can overflow memory on a crafted archive (issues 1046, 1094, 1099). Move to the first release after 4.2.2 when it is out.

Ours: `include/mz_config.h`, `include/CMinizip.h`, `include/module.modulemap`.

`mz_crypt_openssl.c` is only built on Linux, for the tests. The app uses Apple's encryption through `mz_crypt_apple.c`.

`mz_zip_rw.c` is left out on purpose. We use the lower-level `mz_zip.h` and do our own path checks.
