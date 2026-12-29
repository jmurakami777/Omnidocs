// The few names of the JPEG library that the source of qpdf mentions. See `NoJPEG.cpp`.

#ifndef JPEGLIB_H
#define JPEGLIB_H

typedef unsigned int JDIMENSION;
typedef enum { JCS_UNKNOWN, JCS_GRAYSCALE, JCS_RGB, JCS_YCbCr, JCS_CMYK, JCS_YCCK } J_COLOR_SPACE;
struct jpeg_compress_struct;

#ifndef FALSE
#define FALSE 0
#endif

static inline void jpeg_set_quality(struct jpeg_compress_struct *, int, int) {}

#endif
