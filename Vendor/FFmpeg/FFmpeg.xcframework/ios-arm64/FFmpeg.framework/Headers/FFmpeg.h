/*
 * FFmpeg.framework - Umbrella Header
 * FFmpeg 6.1.2 built for iOS arm64 with VideoToolbox
 */

#ifndef FFMPEG_FRAMEWORK_H
#define FFMPEG_FRAMEWORK_H

#include "libavutil/avutil.h"
#include "libavutil/opt.h"
#include "libavutil/imgutils.h"
#include "libavutil/pixdesc.h"
#include "libavutil/hwcontext.h"
#include "libavutil/hwcontext_videotoolbox.h"

#include "libavcodec/avcodec.h"

#include "libavformat/avformat.h"

#include "libavfilter/avfilter.h"

#include "libswscale/swscale.h"

#include "libswresample/swresample.h"

// ffmpeg_main - renamed from main() to avoid symbol conflict
int ffmpeg_main(int argc, char **argv);

// Reset all file-scope and function-local statics in ffmpeg.c
// so ffmpeg_main() can be safely called more than once.
void ffmpeg_reset_statics(void);

#endif /* FFMPEG_FRAMEWORK_H */
