// Decode the lossless library payload to the original sequence of 16-bit words.
#define DR_FLAC_IMPLEMENTATION
#define DR_FLAC_NO_OGG
#include "dr_flac.h"
#include <stdio.h>
int wmain(int argc, wchar_t **argv) {
    if (argc != 3) return 1;
    drflac *src = drflac_open_file_w(argv[1], NULL);
    if (!src || src->channels != 1 || src->bitsPerSample != 16) return 2;
    FILE *dst = _wfopen(argv[2], L"wb");
    if (!dst) return 3;
    drflac_int16 buf[8192];
    size_t n;
    while ((n = drflac_read_pcm_frames_s16(src, 8192, buf)))
        if (fwrite(buf, sizeof(*buf), n, dst) != n) return 4;
    drflac_close(src);
    return fclose(dst) ? 5 : 0;
}
