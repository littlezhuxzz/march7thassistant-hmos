#ifndef M7A_MSLITE_OCR_H
#define M7A_MSLITE_OCR_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define M7A_MSLITE_EXPORT __attribute__((visibility("default"), used))

/**
 * Load MindSpore Lite Kit dynamically and build resident PP-OCRv4 .ms models
 * from `models_dir`. Prefers Kirin NNRt online NPU backend (NPU_*), with
 * automatic per-model fallback to MindSpore CPU FP32 (4 threads).
 *
 * Returns 0 if at least one det and one rec model are ready; negative on error.
 * Writes a JSON status summary into `status_buf` (null-terminated if cap > 0).
 */
M7A_MSLITE_EXPORT int m7a_mslite_init(const char* models_dir, char* status_buf, int status_cap);

/**
 * Run inference on a resident model slot:
 *   0 = det_640x640, 1 = det_960x960,
 *   2 = rec_48x160,  3 = rec_48x320,  4 = rec_48x640
 *
 * Copies float32 inputs/outputs directly between caller numpy buffers and
 * MindSpore Lite tensors with no IPC or temp files.
 * Returns 0 on success; negative on error (details written to `err_buf`).
 */
M7A_MSLITE_EXPORT int m7a_mslite_run(
    int slot,
    const float* in_ptr,
    size_t in_elems,
    float* out_ptr,
    size_t out_elems,
    char* err_buf,
    int err_cap);

/**
 * Fused uint8 HWC BGR -> float32 NCHW normalization + letterbox (-1.0f pad) +
 * det inference + valid-region row copy. `out_elems` must equal
 * `valid_h * valid_w`.
 */
M7A_MSLITE_EXPORT int m7a_mslite_run_det_u8(
    int slot,
    const uint8_t* bgr_ptr,
    int valid_h,
    int valid_w,
    float* out_ptr,
    size_t out_elems,
    char* err_buf,
    int err_cap);

/**
 * Fused uint8 HWC BGR -> float32 NCHW normalization + right zero-pad (0.0f) +
 * rec inference + in-place argmax/max across the 6625-class vocabulary.
 * Returns only `out_steps` (bucket_w / 8) index/probability pairs.
 */
M7A_MSLITE_EXPORT int m7a_mslite_run_rec_u8(
    int slot,
    const uint8_t* bgr_ptr,
    int valid_h,
    int valid_w,
    int32_t* out_idx,
    float* out_prob,
    int out_steps,
    char* err_buf,
    int err_cap);

/**
 * Fused batched uint8 HWC BGR -> float32 NCHW normalization + right zero-pad
 * + rec inference + in-place argmax/max across the 6625-class vocabulary.
 *
 * Slots:
 *   5 = rec_b4x48x160, 6 = rec_b8x48x160,
 *   7 = rec_b4x48x320, 8 = rec_b8x48x320
 *
 * `bgr_concat` packs `count` (1 <= count <= batch) contiguous `(48, valid_ws[i], 3)`
 * crops back-to-back. Unused batch items `[count, batch)` are zero-filled.
 * Writes `count * out_steps` index/probability pairs.
 */
M7A_MSLITE_EXPORT int m7a_mslite_run_rec_batch_u8(
    int slot,
    const uint8_t* bgr_concat,
    const int32_t* valid_ws,
    int count,
    int32_t* out_idx,
    float* out_prob,
    int out_steps,
    char* err_buf,
    int err_cap);

/** Write current JSON engine status into `status_buf`. Returns 0. */
M7A_MSLITE_EXPORT int m7a_mslite_status(char* status_buf, int status_cap);

/** Destroy all resident model handles and release NPU/CPU model memory. */
M7A_MSLITE_EXPORT void m7a_mslite_release(void);

#ifdef __cplusplus
}
#endif

#endif  // M7A_MSLITE_OCR_H
