#ifndef CSPEEX_H
#define CSPEEX_H

/// Decodes an Ogg/Speex recording held in memory into interleaved 16-bit PCM.
/// Returns the number of sample frames (samples per channel), or -1 when the data is not
/// Speex or is damaged. `*out` is allocated with malloc; the caller frees it.
long mot_speex_decode(const unsigned char *data, long length, short **out, int *rate, int *channels);

#endif
