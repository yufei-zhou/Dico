#include "CSpeex.h"
#include <ogg/ogg.h>
#include <speex/speex.h>
#include <speex/speex_header.h>
#include <speex/speex_stereo.h>
#include <speex/speex_callbacks.h>
#include <stdlib.h>
#include <string.h>

#define MAX_FRAME 2000
/* Ten minutes at 48 kHz stereo: recordings are a few seconds long. */
#define MAX_SAMPLES (48000L * 2 * 600)

long mot_speex_decode(const unsigned char *data, long length, short **out, int *rate, int *channels) {
    if (!data || length < 28 || !out || !rate || !channels) return -1;
    ogg_sync_state oy;
    ogg_stream_state os;
    ogg_page og;
    ogg_packet op;
    SpeexBits bits;
    SpeexStereoState stereo = SPEEX_STEREO_STATE_INIT;
    void *st = NULL;
    int stream_ready = 0, frame_size = 0, frames_per_packet = 1, extra_headers = 0, nb_channels = 1, failed = 0;
    long packets = 0, used = 0, capacity = 0, serial = -1;
    short *pcm = NULL;
    short frame[MAX_FRAME * 2];

    ogg_sync_init(&oy);
    speex_bits_init(&bits);
    char *buffer = ogg_sync_buffer(&oy, length);
    if (!buffer) { speex_bits_destroy(&bits); ogg_sync_clear(&oy); return -1; }
    memcpy(buffer, data, (size_t)length);
    ogg_sync_wrote(&oy, length);

    while (!failed && ogg_sync_pageout(&oy, &og) == 1) {
        if (!stream_ready) {
            serial = ogg_page_serialno(&og);
            if (ogg_stream_init(&os, (int)serial) != 0) { failed = 1; break; }
            stream_ready = 1;
        }
        if (ogg_page_serialno(&og) != serial) continue;   /* another logical stream: ignored */
        ogg_stream_pagein(&os, &og);
        while (!failed && ogg_stream_packetout(&os, &op) == 1) {
            if (packets == 0) {
                SpeexHeader *header = speex_packet_to_header((char *)op.packet, (int)op.bytes);
                if (!header) { failed = 1; break; }
                const SpeexMode *mode = header->mode >= 0 && header->mode < SPEEX_NB_MODES ? speex_lib_get_mode(header->mode) : NULL;
                if (mode && header->speex_version_id <= 1 && mode->bitstream_version == header->mode_bitstream_version) st = speex_decoder_init(mode);
                if (st) {
                    int enhance = 1;
                    spx_int32_t r = header->rate;
                    speex_decoder_ctl(st, SPEEX_SET_ENH, &enhance);
                    speex_decoder_ctl(st, SPEEX_GET_FRAME_SIZE, &frame_size);
                    speex_decoder_ctl(st, SPEEX_SET_SAMPLING_RATE, &r);
                    *rate = (int)r;
                    nb_channels = header->nb_channels == 2 ? 2 : 1;
                    frames_per_packet = header->frames_per_packet > 0 ? header->frames_per_packet : 1;
                    extra_headers = header->extra_headers > 0 ? header->extra_headers : 0;
                    if (nb_channels == 2) {
                        SpeexCallback callback;
                        callback.callback_id = SPEEX_INBAND_STEREO;
                        callback.func = speex_std_stereo_request_handler;
                        callback.data = &stereo;
                        speex_decoder_ctl(st, SPEEX_SET_HANDLER, &callback);
                    }
                }
                speex_header_free(header);
                if (!st || frame_size <= 0 || frame_size > MAX_FRAME || *rate < 4000 || *rate > 96000) failed = 1;
            } else if (packets > 1L + extra_headers && !(op.e_o_s && op.bytes < 2)) {   /* long: the header's count may be INT_MAX */
                speex_bits_read_from(&bits, (char *)op.packet, (int)op.bytes);
                for (int j = 0; j < frames_per_packet; j++) {
                    int ret = speex_decode_int(st, &bits, frame);
                    if (ret == -1) break;                       /* end of the packet */
                    if (ret == -2 || speex_bits_remaining(&bits) < 0) { failed = used == 0; goto done; }
                    if (nb_channels == 2) speex_decode_stereo_int(frame, frame_size, &stereo);
                    long n = (long)frame_size * nb_channels;
                    if (used + n > MAX_SAMPLES) goto done;
                    if (used + n > capacity) {
                        capacity = capacity ? capacity * 2 : 32768;
                        while (capacity < used + n) capacity *= 2;
                        short *grown = realloc(pcm, (size_t)capacity * sizeof(short));
                        if (!grown) { failed = 1; goto done; }
                        pcm = grown;
                    }
                    memcpy(pcm + used, frame, (size_t)n * sizeof(short));
                    used += n;
                }
            }
            packets++;
        }
    }
done:
    if (st) speex_decoder_destroy(st);
    speex_bits_destroy(&bits);
    if (stream_ready) ogg_stream_clear(&os);
    ogg_sync_clear(&oy);
    if (failed || used == 0) { free(pcm); return -1; }
    *out = pcm;
    *channels = nb_channels;
    return used / nb_channels;
}
