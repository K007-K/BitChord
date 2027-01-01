// Accelerate implementation of Android BitChord's StemSeparator and StemCut (GPL-3.0).
#include <KaraokeDSP.h>
#include <KaraokeInference.h>
#include <Accelerate/Accelerate.h>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <new>

namespace {
constexpr int N = 4096, hop = 1024, bins = N/2 + 1, columns = 338;
constexpr int plane = bins * columns, padded = (columns - 1) * hop;
constexpr double modelRate = 44100;
struct Transform {
    FFTSetup setup = vDSP_create_fftsetup(12, kFFTRadix2);
    float re[N], im[N];
    ~Transform() { if (setup) vDSP_destroy_fftsetup(setup); }
    void run(FFTDirection direction) {
        DSPSplitComplex data{re, im};
        vDSP_fft_zip(setup, &data, 1, 12, direction);
    }
};
}

// SCNet expects centered, reflect-padded rectangular frames with a unitary transform.
// Normalization is shared across the real and imaginary planes of both channels.
bool bc_stem_input(const float *left, const float *right, int count, float *input, float *mean, float *sigma) {
    Transform fft;
    if (!fft.setup || count < 1 || count > padded) return false;
    for (int c = 0; c < 2; ++c) {
        const auto *x = c ? right : left;
        for (int f = 0; f < columns; ++f) {
            for (int i = 0; i < N; ++i) {
                int j = std::abs(f * hop - N/2 + i);
                if (j >= padded) j = 2 * padded - 2 - j;
                fft.re[i] = j < count ? x[j] : 0;
            }
            std::fill_n(fft.im, N, 0.f);
            fft.run(FFT_FORWARD);
            for (int k = 0; k < bins; ++k) {
                int index = c * 2 * plane + k * columns + f;
                input[index] = fft.re[k] / 64.f;
                input[index + plane] = fft.im[k] / 64.f;
            }
        }
    }
    double sum = 0, squares = 0;
    for (int i = 0; i < 4 * plane; ++i) sum += input[i];
    *mean = sum / (4 * plane);
    for (int i = 0; i < 4 * plane; ++i) {
        double d = input[i] - *mean;
        squares += d * d;
    }
    *sigma = std::sqrt(squares / (4 * plane - 1));
    if (!std::isfinite(*sigma)) return false;
    float scale = 1.f / (1e-5f + *sigma);
    for (int i = 0; i < 4 * plane; ++i) input[i] = (input[i] - *mean) * scale;
    return true;
}

// SCNet predicts complex spectra, not masks. Reconstruct each stem with
// the same rectangular frames as bc_stem_input. Keep just one overlap
// buffer and pack each completed hop directly into the published window.
bool bc_stem_synthesize(const float *output, float mean, float sigma, int samples, uint16_t *stems) {
    if (samples <= 0 || samples > (columns - 2) * hop) return false;
    Transform fft;
    if (!fft.setup) return false;
    for (int channel = 0; channel < 2; ++channel) {
        for (int stem = 0; stem < 4; ++stem) {
            float overlap[N] = {};
            const float *real = output + (4 * stem + 2 * channel) * plane;
            for (int f = 0; f < columns && f * hop - N/2 < samples; ++f) {
                for (int k = 0; k < bins; ++k) {
                    int index = k * columns + f;
                    fft.re[k] = real[index] * sigma + mean;
                    fft.im[k] = real[plane + index] * sigma + mean;
                    if (k > 0 && k < N/2) {
                        fft.re[N-k] = fft.re[k];
                        fft.im[N-k] = -fft.im[k];
                    }
                }
                fft.run(FFT_INVERSE);
                vDSP_vadd(overlap, 1, fft.re, 1, overlap, 1, N);
                int start = f * hop - N/2;
                if (start >= 0) {
                    // Unitary FFT. The first unpadded hop has three contributing frames.
                    float scale = 1.f / (64 * (start == 0 ? 3 : 4));
                    for (int i = 0; i < hop && start + i < samples; ++i) {
                        float value = overlap[i] * scale;
                        if (!std::isfinite(value) || std::abs(value) > 65504.f) return false;
                        __fp16 packed = value;
                        std::memcpy(stems + (start + i) * 8 + channel * 4 + stem, &packed, sizeof(packed));
                    }
                }
                std::memmove(overlap, overlap + hop, (N - hop) * sizeof(float));
                std::fill_n(overlap + N - hop, hop, 0.f);
            }
        }
    }
    return true;
}

struct BCStemMixer {
    Transform fft;
    float window[N], history[2][N], sum[2][N], ready[2][hop], gain[4];
    int filled, wet, priming, blend;
    // The playback tap can run at 48 kHz or higher. Interpolate only the
    // separated part. A common gain always uses the original full-band PCM.
    static constexpr int phases = 256, radius = 6;
    float kernel[phases][2 * radius];
    BCStemMixer() {
        vDSP_hann_window(window, N, vDSP_HANN_DENORM);
        bc_stem_reset(this);
        for (int p = 0; p < phases; ++p) {
            double sum = 0;
            for (int j = 0; j < 2 * radius; ++j) {
                double x = M_PI * (j - radius + 1 - double(p) / phases);
                double weight = x == 0 ? 1 : std::sin(x) / x * (0.5 + 0.5 * std::cos(x / radius));
                kernel[p][j] = weight;
                sum += weight;
            }
            for (float &w : kernel[p]) w /= sum;
        }
    }

    // AVPlayer can report the start of preroll rather than the decoded
    // sample under the tap. Compare the sum of the stems with the original
    // stereo history before adding them together. Bound the work per hop.
    int offset = 0;
    double match(const uint16_t *stems, int samples, double centre, double step, int shift) const {
        double dot = 0, source = 0, estimate = 0;
        for (int i = -hop; i < hop; i += 23) {
            double position = centre + (shift + i) * step;
            if (position < 0 || position >= samples - 1) continue;
            int k = int(position);
            float t = float(position - k);
            for (int c = 0; c < 2; ++c) {
                __fp16 first[4], next[4];
                auto p = stems + k * 8 + c * 4;
                std::memcpy(first, p, sizeof(first));
                std::memcpy(next, p + 8, sizeof(next));
                float sum = 0;
                for (int s = 0; s < 4; ++s) sum += first[s] + t * (next[s] - first[s]);
                float x = history[c][N/2 + i];
                dot += x * sum;
                source += x * x;
                estimate += sum * sum;
            }
        }
        return source > 1e-9 && estimate > 1e-9 ? dot / std::sqrt(source * estimate) : 0;
    }

    bool align(const uint16_t *stems, int samples, double &centre, double step) {
        double best = match(stems, samples, centre, step, offset);
        if (best < 0.98) {
            int candidate = offset;
            for (int shift = -N; shift <= 2*N; shift += hop) {
                if (shift == offset) continue;
                double score = match(stems, samples, centre, step, shift);
                if (score > best + 0.01) {
                    candidate = shift;
                    best = score;
                }
            }
            // Rounding a tap timestamp can move it by one source sample.
            int base = int(std::round(double(candidate) / hop)) * hop;
            for (int shift : {base, base - 1, base + 1}) {
                double score = match(stems, samples, centre, step, shift);
                if (score > best + 0.005) {
                    candidate = shift;
                    best = score;
                }
            }
            if (best < 0.75) return false;
            offset = candidate;
        }
        centre += offset * step;
        return true;
    }

    void mixStems(float *acc, const float *x, int channel, const uint16_t *stems, int samples,
                  double centre, double step, float ceiling) {
        const float common = *std::min_element(gain, gain + 4);
        auto mixed = [&](int index) {
            __fp16 parts[4];
            std::memcpy(parts, stems + index * 8 + channel * 4, sizeof(parts));
            float result = 0;
            for (int s = 0; s < 4; ++s) result += (gain[s] - common) * parts[s];
            return result;
        };
        // Cache the mixed samples for neighbouring interpolation taps.
        // The vocal FFT scratch space is idle during four-stem playback.
        int base = -N;
        for (int i = 0; i < N; ++i) {
            double position = centre + (i - N/2) * step;
            float value = x[i] * ceiling;
            if (position >= 0 && position < samples) {
                int fixed = int(position * phases + 0.5);
                int index = std::min(samples - 1, fixed / phases), phase = fixed % phases;
                value = x[i] * common;
                if (!phase) {
                    value += mixed(index);
                } else {
                    int first = index - radius + 1;
                    if (first < base || first + 2 * radius > base + hop) {
                        base = first;
                        for (int j = 0; j < hop; ++j)
                            fft.re[j] = mixed(std::clamp(base + j, 0, samples - 1));
                    }
                    for (int j = 0; j < 2 * radius; ++j)
                        value += kernel[phase][j] * fft.re[first - base + j];
                }
            }
            acc[i] += value * window[i] * window[i] / 1.5f;
        }
    }

    void frame(const uint8_t *mask, const uint16_t *stems, int samples, double centre,
               double step, double rate, const float *levels) {
        bool unity = true;
        for (int s = 0; s < 4; ++s) {
            float delta = levels[s] - gain[s];
            gain[s] = std::abs(delta) < 0.01f ? levels[s] : gain[s] + delta * 0.5f;
            unity &= gain[s] == 1.f;
        }
        // Without separation we can still honor the common gain ceiling. In
        // particular, a seek with all stems muted must never reveal the input.
        const float ceiling = *std::max_element(gain, gain + 4);
        // If the decoded copy doesn't match, keep the delayed original at
        // the gain ceiling. Equal levels never need separation or alignment.
        if (stems && (*std::min_element(gain, gain + 4) == ceiling ||
                      !align(stems, samples, centre, step))) stems = nullptr;
        if (((mask || stems) && !unity) || ceiling < 1.f) wet = N / hop;
        for (int c = 0; c < 2; ++c) {
            float *x = history[c], *acc = sum[c];
            if (stems && !unity) {
                mixStems(acc, x, c, stems, samples, centre, step, ceiling);
            } else if (mask && !unity) {
                vDSP_vmul(x, 1, window, 1, fft.re, 1, N);
                std::fill_n(fft.im, N, 0.f);
                fft.run(FFT_FORWARD);
                for (int k = 0; k < bins; ++k) {
                    int bin = std::min(bins - 1, int(k * rate / modelRate + 0.5));
                    const auto *share = mask + (c * bins + bin) * 4;
                    float kept = 0, total = 0;
                    for (int s = 0; s < 4; ++s) {
                        total += share[s];
                        kept += gain[s] * share[s];
                    }
                    float ratio = total > 0 ? kept / total : 1.f;
                    fft.re[k] *= ratio;
                    fft.im[k] *= ratio;
                    if (k > 0 && k < N/2) {
                        fft.re[N-k] = fft.re[k];
                        fft.im[N-k] = -fft.im[k];
                    }
                }
                fft.run(FFT_INVERSE);
                // Four quarter-hop Hann squared windows sum to 1.5.
                for (int i = 0; i < N; ++i) acc[i] += fft.re[i] * window[i] / (N * 1.5f);
            } else {
                for (int i = 0; i < N; ++i) acc[i] += ceiling * x[i] * window[i] * window[i] / 1.5f;
            }
            std::copy_n(wet ? acc : x, hop, ready[c]);
            std::memmove(acc, acc + hop, (N - hop) * sizeof(float));
            std::fill_n(acc + N - hop, hop, 0.f);
            std::memmove(x, x + hop, (N - hop) * sizeof(float));
        }
        if (wet > 0) --wet;
    }
};

BCStemMixer *bc_stem_create() {
    auto *m = new (std::nothrow) BCStemMixer;
    if (m && !m->fft.setup) { delete m; return nullptr; }
    return m;
}
void bc_stem_destroy(BCStemMixer *m) { delete m; }
void bc_stem_reset(BCStemMixer *m) {
    m->filled = m->wet = m->blend = 0;
    m->offset = 0;
    m->priming = N;
    std::memset(m->history, 0, sizeof(m->history));
    std::memset(m->sum, 0, sizeof(m->sum));
    std::memset(m->ready, 0, sizeof(m->ready));
    std::fill_n(m->gain, 4, 1.f);
}

double bc_stem_process(BCStemMixer *m, float *left, float *right, int stride, int count,
                     double rate, double start, double secondsPerFrame,
                     const uint8_t *shares, int frames,
                     const uint16_t *stems, int samples, const float *levels, bool enabled) {
    if (m->priming == N) std::copy_n(levels, 4, m->gain);
    const float liveGain = enabled ? *std::max_element(levels, levels + 4) : 1.f;
    for (int i = 0; i < count; ++i) {
        if (!enabled && !m->blend) return 0;
        m->history[0][N - hop + m->filled] = left[i * stride];
        m->history[1][N - hop + m->filled] = right[i * stride];
        // A reset (including a seek) leaves N invalid output frames. Keep the
        // same gain ceiling during priming and the splice to delayed output.
        // A missing mask still uses the same delayed timeline as separated audio.
        if (m->priming) {
            left[i * stride] *= liveGain;
            right[i * stride] *= liveGain;
            --m->priming;
        } else if (enabled && m->blend == hop) {
            left[i * stride] = m->ready[0][m->filled];
            right[i * stride] = m->ready[1][m->filled];
        } else {
            m->blend = enabled ? std::min(hop, m->blend + 1) : m->blend - 1;
            const float t = float(m->blend) / hop;
            const float weight = t * t * (3.f - 2.f * t);
            left[i * stride] *= liveGain;
            right[i * stride] *= liveGain;
            left[i * stride] += weight * (m->ready[0][m->filled] - left[i * stride]);
            right[i * stride] += weight * (m->ready[1][m->filled] - right[i * stride]);
        }
        if (++m->filled == hop) {
            m->filled = 0;
            const double centre = start + (i + 1 - N/2) * secondsPerFrame;
            const long f = std::lround(centre * modelRate / hop);
            m->frame(shares && f >= 0 && f < frames ? shares + f * 2 * bins * 4 : nullptr,
                     stems, samples, centre * modelRate, secondsPerFrame * modelRate, rate, levels);
        }
    }
    const double t = double(m->blend) / hop;
    return N * t * t * (3 - 2 * t);
}

// open-unmix and SCNet share the same 44.1 kHz, 4096-point, 1024-hop frame grid.
bool bc_vocal_shares(const float *input, const float *output, int width, int frames, uint8_t *shares) {
    if (frames <= 0 || frames > width) return false;
    for (int row = 0; row < 2 * bins; ++row) {
        for (int f = 0; f < frames; ++f) {
            const int i = row * width + f;
            if (!std::isfinite(output[i]) || !std::isfinite(input[i])) return false;
            const float voice = input[i] > 1e-6f ? std::clamp(output[i] / input[i], 0.f, 1.f) : 0.f;
            auto *dst = shares + (f * 2 * bins + row) * 4;
            dst[0] = dst[1] = 0;
            dst[3] = uint8_t(255.f * voice + 0.5f);
            dst[2] = 255 - dst[3];
        }
    }
    return true;
}
