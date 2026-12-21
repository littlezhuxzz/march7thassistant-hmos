#include "mslite_ocr.h"

#include <dlfcn.h>
#include <hilog/log.h>
#include <mindspore/context.h>
#include <mindspore/data_type.h>
#include <mindspore/model.h>
#include <mindspore/status.h>
#include <mindspore/tensor.h>
#include <mindspore/types.h>

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>

#define MSL_OCR_TAG "MSL_OCR"
#define MSL_LOGI(...) OH_LOG_Print(LOG_APP, LOG_INFO, 0x0000, MSL_OCR_TAG, __VA_ARGS__)
#define MSL_LOGW(...) OH_LOG_Print(LOG_APP, LOG_WARN, 0x0000, MSL_OCR_TAG, __VA_ARGS__)
#define MSL_LOGE(...) OH_LOG_Print(LOG_APP, LOG_ERROR, 0x0000, MSL_OCR_TAG, __VA_ARGS__)

namespace {

constexpr int kSlotCount = 9;
constexpr int kRequiredSlotCount = 5;
constexpr int kCpuThreads = 4;
constexpr int kRecHeight = 48;
constexpr int kRecVocabSize = 6625;

struct SlotSpec {
    int slot;
    const char* key;
    const char* filename;
    int batch;
    int height;
    int width;
    size_t inElems;
    size_t outElems;
    bool optional;
};

constexpr SlotSpec kSlots[kSlotCount] = {
    {0, "det_640",    "ppocrv4_det_640x640_hsrelu.ms",   1, 640, 640, 1u * 3u * 640u * 640u, 1u * 1u * 640u * 640u, false},
    {1, "det_960",    "ppocrv4_det_960x960_hsrelu.ms",   1, 960, 960, 1u * 3u * 960u * 960u, 1u * 1u * 960u * 960u, false},
    {2, "rec_160",    "ppocrv4_rec_48x160_hsrelu.ms",    1, 48,  160, 1u * 3u * 48u * 160u,  1u * 20u * 6625u,        false},
    {3, "rec_320",    "ppocrv4_rec_48x320_hsrelu.ms",    1, 48,  320, 1u * 3u * 48u * 320u,  1u * 40u * 6625u,        false},
    {4, "rec_640",    "ppocrv4_rec_48x640_hsrelu.ms",    1, 48,  640, 1u * 3u * 48u * 640u,  1u * 80u * 6625u,        false},
    {5, "rec_b4_160", "ppocrv4_rec_b4x48x160_hsrelu.ms", 4, 48,  160, 4u * 3u * 48u * 160u,  4u * 20u * 6625u,        true},
    {6, "rec_b8_160", "ppocrv4_rec_b8x48x160_hsrelu.ms", 8, 48,  160, 8u * 3u * 48u * 160u,  8u * 20u * 6625u,        true},
    {7, "rec_b4_320", "ppocrv4_rec_b4x48x320_hsrelu.ms", 4, 48,  320, 4u * 3u * 48u * 320u,  4u * 40u * 6625u,        true},
    {8, "rec_b8_320", "ppocrv4_rec_b8x48x320_hsrelu.ms", 8, 48,  320, 8u * 3u * 48u * 320u,  8u * 40u * 6625u,        true},
};

const float* GetNormLut() {
    static float lut[256];
    static bool ready = false;
    if (!ready) {
        for (int i = 0; i < 256; ++i) {
            lut[i] = (static_cast<float>(i) * (1.0f / 255.0f) - 0.5f) / 0.5f;
        }
        ready = true;
    }
    return lut;
}

void FillNormalizedInputU8(
    const uint8_t* bgr,
    int validH,
    int validW,
    int targetH,
    int targetW,
    float padVal,
    float* dst) {
    const float* lut = GetNormLut();
    const size_t plane = static_cast<size_t>(targetH) * static_cast<size_t>(targetW);
    float* p0 = dst;
    float* p1 = dst + plane;
    float* p2 = dst + 2u * plane;

    for (int y = 0; y < validH; ++y) {
        const uint8_t* row = bgr + static_cast<size_t>(y) * static_cast<size_t>(validW) * 3u;
        const size_t rowOff = static_cast<size_t>(y) * static_cast<size_t>(targetW);
        float* r0 = p0 + rowOff;
        float* r1 = p1 + rowOff;
        float* r2 = p2 + rowOff;
        for (int x = 0; x < validW; ++x) {
            const size_t idx = static_cast<size_t>(x) * 3u;
            r0[x] = lut[row[idx]];
            r1[x] = lut[row[idx + 1u]];
            r2[x] = lut[row[idx + 2u]];
        }
        if (validW < targetW) {
            const size_t rem = static_cast<size_t>(targetW - validW);
            std::fill_n(r0 + validW, rem, padVal);
            std::fill_n(r1 + validW, rem, padVal);
            std::fill_n(r2 + validW, rem, padVal);
        }
    }
    if (validH < targetH) {
        const size_t start = static_cast<size_t>(validH) * static_cast<size_t>(targetW);
        const size_t rem = plane - start;
        std::fill_n(p0 + start, rem, padVal);
        std::fill_n(p1 + start, rem, padVal);
        std::fill_n(p2 + start, rem, padVal);
    }
}

struct MsApi {
    void* handle = nullptr;
    std::string loadErr;

    NNRTDeviceDesc* (*getAllNnrtDescs)(size_t*) = nullptr;
    NNRTDeviceDesc* (*getElemNnrtDesc)(NNRTDeviceDesc*, size_t) = nullptr;
    void (*destroyNnrtDescs)(NNRTDeviceDesc**) = nullptr;
    const char* (*getNnrtName)(const NNRTDeviceDesc*) = nullptr;
    OH_AI_NNRTDeviceType (*getNnrtType)(const NNRTDeviceDesc*) = nullptr;

    OH_AI_ContextHandle (*ctxCreate)(void) = nullptr;
    void (*ctxDestroy)(OH_AI_ContextHandle*) = nullptr;
    void (*ctxSetThreadNum)(OH_AI_ContextHandle, int32_t) = nullptr;
    void (*ctxSetAffinityMode)(OH_AI_ContextHandle, int) = nullptr;
    void (*ctxAddDeviceInfo)(OH_AI_ContextHandle, OH_AI_DeviceInfoHandle) = nullptr;

    OH_AI_DeviceInfoHandle (*devCreate)(OH_AI_DeviceType) = nullptr;
    OH_AI_DeviceInfoHandle (*devCreateNnrtByName)(const char*) = nullptr;
    void (*devSetEnableFp16)(OH_AI_DeviceInfoHandle, bool) = nullptr;
    void (*devSetPerfMode)(OH_AI_DeviceInfoHandle, OH_AI_PerformanceMode) = nullptr;
    void (*devSetPriority)(OH_AI_DeviceInfoHandle, OH_AI_Priority) = nullptr;

    OH_AI_ModelHandle (*modelCreate)(void) = nullptr;
    void (*modelDestroy)(OH_AI_ModelHandle*) = nullptr;
    OH_AI_Status (*modelBuildFromFile)(OH_AI_ModelHandle, const char*, OH_AI_ModelType, OH_AI_ContextHandle) = nullptr;
    OH_AI_TensorHandleArray (*modelGetInputs)(OH_AI_ModelHandle) = nullptr;
    OH_AI_TensorHandleArray (*modelGetOutputs)(OH_AI_ModelHandle) = nullptr;
    OH_AI_Status (*modelPredict)(OH_AI_ModelHandle, OH_AI_TensorHandleArray, OH_AI_TensorHandleArray*,
                                 OH_AI_KernelCallBack, OH_AI_KernelCallBack) = nullptr;

    OH_AI_DataType (*tensorGetDataType)(OH_AI_TensorHandle) = nullptr;
    size_t (*tensorGetDataSize)(OH_AI_TensorHandle) = nullptr;
    void* (*tensorGetMutableData)(OH_AI_TensorHandle) = nullptr;
    const void* (*tensorGetData)(OH_AI_TensorHandle) = nullptr;
};

struct LoadedSlot {
    OH_AI_ModelHandle model = nullptr;
    bool ready = false;
    bool onNpu = false;
    std::string backend;
    double buildMs = 0.0;
    std::string error;
};

std::mutex g_mu;
MsApi g_ms;
LoadedSlot g_slots[kSlotCount];
bool g_initialized = false;
std::string g_deviceName;
std::string g_modelsDir;
std::string g_lastError;

void CopyStr(char* dst, int cap, const std::string& src) {
    if (!dst || cap <= 0) return;
    size_t n = std::min(src.size(), static_cast<size_t>(cap - 1));
    if (n > 0) std::memcpy(dst, src.data(), n);
    dst[n] = '\0';
}

std::string JsonEscape(const std::string& in) {
    std::string out;
    out.reserve(in.size() + 8);
    for (unsigned char c : in) {
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    snprintf(buf, sizeof(buf), "\\u%04x", c);
                    out += buf;
                } else {
                    out += static_cast<char>(c);
                }
        }
    }
    return out;
}

std::string Q(const std::string& s) {
    return "\"" + JsonEscape(s) + "\"";
}

double MsSince(std::chrono::steady_clock::time_point t0, std::chrono::steady_clock::time_point t1) {
    return std::chrono::duration<double, std::milli>(t1 - t0).count();
}

template <typename T>
bool LoadSym(void* h, const char* name, T* out, std::string& err) {
    void* p = dlsym(h, name);
    if (!p) {
        err = std::string("dlsym failed: ") + name;
        return false;
    }
    *out = reinterpret_cast<T>(p);
    return true;
}

bool EnsureMsLoaded() {
    if (g_ms.handle) return true;
    g_ms.loadErr.clear();
    void* h = dlopen("libmindspore_lite_ndk.so", RTLD_LAZY);
    if (!h) {
        const char* e = dlerror();
        g_ms.loadErr = e ? e : "dlopen(libmindspore_lite_ndk.so) failed";
        return false;
    }
    bool ok = true;
    ok = ok && LoadSym(h, "OH_AI_GetAllNNRTDeviceDescs", &g_ms.getAllNnrtDescs, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_GetElementOfNNRTDeviceDescs", &g_ms.getElemNnrtDesc, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_DestroyAllNNRTDeviceDescs", &g_ms.destroyNnrtDescs, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_GetNameFromNNRTDeviceDesc", &g_ms.getNnrtName, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_GetTypeFromNNRTDeviceDesc", &g_ms.getNnrtType, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ContextCreate", &g_ms.ctxCreate, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ContextDestroy", &g_ms.ctxDestroy, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ContextSetThreadNum", &g_ms.ctxSetThreadNum, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ContextSetThreadAffinityMode", &g_ms.ctxSetAffinityMode, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ContextAddDeviceInfo", &g_ms.ctxAddDeviceInfo, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_DeviceInfoCreate", &g_ms.devCreate, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_CreateNNRTDeviceInfoByName", &g_ms.devCreateNnrtByName, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_DeviceInfoSetEnableFP16", &g_ms.devSetEnableFp16, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_DeviceInfoSetPerformanceMode", &g_ms.devSetPerfMode, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_DeviceInfoSetPriority", &g_ms.devSetPriority, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ModelCreate", &g_ms.modelCreate, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ModelDestroy", &g_ms.modelDestroy, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ModelBuildFromFile", &g_ms.modelBuildFromFile, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ModelGetInputs", &g_ms.modelGetInputs, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ModelGetOutputs", &g_ms.modelGetOutputs, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_ModelPredict", &g_ms.modelPredict, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_TensorGetDataType", &g_ms.tensorGetDataType, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_TensorGetDataSize", &g_ms.tensorGetDataSize, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_TensorGetMutableData", &g_ms.tensorGetMutableData, g_ms.loadErr);
    ok = ok && LoadSym(h, "OH_AI_TensorGetData", &g_ms.tensorGetData, g_ms.loadErr);
    if (!ok) {
        dlclose(h);
        return false;
    }
    g_ms.handle = h;
    return true;
}

std::string DetectOnlineNpuName() {
    size_t num = 0;
    NNRTDeviceDesc* descs = g_ms.getAllNnrtDescs(&num);
    if (!descs || num == 0) return "";
    std::string preferred;
    std::string fallbackAccel;
    for (size_t i = 0; i < num; ++i) {
        NNRTDeviceDesc* d = g_ms.getElemNnrtDesc(descs, i);
        if (!d) continue;
        OH_AI_NNRTDeviceType t = g_ms.getNnrtType(d);
        const char* rawName = g_ms.getNnrtName(d);
        if (t != OH_AI_NNRTDEVICE_ACCELERATOR || !rawName || rawName[0] == '\0') continue;
        std::string name(rawName);
        if (name.rfind("NPU_", 0) == 0 && preferred.empty()) {
            preferred = name;
        } else if (name != "HIAI_F" && fallbackAccel.empty()) {
            fallbackAccel = name;
        }
    }
    g_ms.destroyNnrtDescs(&descs);
    return !preferred.empty() ? preferred : fallbackAccel;
}

void ReleaseLocked() {
    for (int i = 0; i < kSlotCount; ++i) {
        if (g_slots[i].model && g_ms.handle && g_ms.modelDestroy) {
            g_ms.modelDestroy(&g_slots[i].model);
        }
        g_slots[i] = LoadedSlot{};
    }
    g_initialized = false;
    g_deviceName.clear();
}

bool TryBuildSlot(const SlotSpec& spec, const std::string& fullPath, const std::string& npuName,
                  bool useNpu, LoadedSlot& out) {
    OH_AI_ContextHandle ctx = g_ms.ctxCreate();
    if (!ctx) {
        out.error = "OH_AI_ContextCreate failed";
        return false;
    }
    g_ms.ctxSetThreadNum(ctx, kCpuThreads);
    g_ms.ctxSetAffinityMode(ctx, 1);  // big cores first

    if (useNpu) {
        OH_AI_DeviceInfoHandle nnrtInfo = g_ms.devCreateNnrtByName(npuName.c_str());
        if (!nnrtInfo) {
            g_ms.ctxDestroy(&ctx);
            out.error = "OH_AI_CreateNNRTDeviceInfoByName failed";
            return false;
        }
        g_ms.devSetPerfMode(nnrtInfo, OH_AI_PERFORMANCE_HIGH);
        g_ms.devSetPriority(nnrtInfo, OH_AI_PRIORITY_HIGH);
        g_ms.ctxAddDeviceInfo(ctx, nnrtInfo);
    } else {
        OH_AI_DeviceInfoHandle cpuInfo = g_ms.devCreate(OH_AI_DEVICETYPE_CPU);
        if (!cpuInfo) {
            g_ms.ctxDestroy(&ctx);
            out.error = "OH_AI_DeviceInfoCreate(CPU) failed";
            return false;
        }
        // Keep FP32 on CPU fallback: det overflows to NaN on MindSpore CPU FP16.
        g_ms.devSetEnableFp16(cpuInfo, false);
        g_ms.ctxAddDeviceInfo(ctx, cpuInfo);
    }

    OH_AI_ModelHandle model = g_ms.modelCreate();
    if (!model) {
        g_ms.ctxDestroy(&ctx);
        out.error = "OH_AI_ModelCreate failed";
        return false;
    }

    auto t0 = std::chrono::steady_clock::now();
    OH_AI_Status st = g_ms.modelBuildFromFile(model, fullPath.c_str(), OH_AI_MODELTYPE_MINDIR, ctx);
    auto t1 = std::chrono::steady_clock::now();
    g_ms.ctxDestroy(&ctx);

    if (st != OH_AI_STATUS_SUCCESS) {
        g_ms.modelDestroy(&model);
        std::ostringstream oss;
        oss << "ModelBuildFromFile failed (0x" << std::hex << static_cast<uint32_t>(st) << ")";
        out.error = oss.str();
        return false;
    }

    OH_AI_TensorHandleArray inputs = g_ms.modelGetInputs(model);
    OH_AI_TensorHandleArray outputs = g_ms.modelGetOutputs(model);
    if (inputs.handle_num == 0 || outputs.handle_num == 0) {
        g_ms.modelDestroy(&model);
        out.error = "model has empty inputs or outputs";
        return false;
    }
    OH_AI_TensorHandle in0 = inputs.handle_list[0];
    OH_AI_TensorHandle out0 = outputs.handle_list[0];
    size_t wantInBytes = spec.inElems * sizeof(float);
    size_t wantOutBytes = spec.outElems * sizeof(float);
    if (g_ms.tensorGetDataType(in0) != OH_AI_DATATYPE_NUMBERTYPE_FLOAT32 ||
        g_ms.tensorGetDataType(out0) != OH_AI_DATATYPE_NUMBERTYPE_FLOAT32 ||
        g_ms.tensorGetDataSize(in0) != wantInBytes ||
        g_ms.tensorGetDataSize(out0) != wantOutBytes) {
        std::ostringstream oss;
        oss << "unexpected tensor spec: inBytes=" << g_ms.tensorGetDataSize(in0)
            << "(want " << wantInBytes << ") outBytes=" << g_ms.tensorGetDataSize(out0)
            << "(want " << wantOutBytes << ")";
        g_ms.modelDestroy(&model);
        out.error = oss.str();
        return false;
    }

    out.model = model;
    out.ready = true;
    out.onNpu = useNpu;
    out.backend = useNpu ? ("nnrt:" + npuName) : "cpu_fp32";
    out.buildMs = MsSince(t0, t1);
    out.error.clear();
    return true;
}

std::string BuildStatusJsonLocked() {
    int readyCount = 0;
    int npuCount = 0;
    bool detReady = false;
    bool recReady = false;
    for (int i = 0; i < kSlotCount; ++i) {
        if (g_slots[i].ready) {
            readyCount++;
            if (g_slots[i].onNpu) npuCount++;
            if (i <= 1) detReady = true;
            else if (i <= 4) recReady = true;
        }
    }
    std::string mode = "unavailable";
    if (readyCount > 0 && detReady && recReady) {
        if (npuCount == readyCount) mode = "mslite_npu";
        else if (npuCount > 0) mode = "mslite_hybrid";
        else mode = "mslite_cpu";
    }

    std::ostringstream oss;
    oss.precision(2);
    oss << std::fixed;
    oss << "{\"loaded\":" << (g_ms.handle ? "true" : "false")
        << ",\"initialized\":" << (g_initialized ? "true" : "false")
        << ",\"ready\":" << ((detReady && recReady) ? "true" : "false")
        << ",\"mode\":" << Q(mode)
        << ",\"device\":" << Q(g_deviceName)
        << ",\"readyCount\":" << readyCount
        << ",\"npuCount\":" << npuCount
        << ",\"modelsDir\":" << Q(g_modelsDir)
        << ",\"error\":" << Q(g_lastError.empty() ? g_ms.loadErr : g_lastError)
        << ",\"models\":[";
    for (int i = 0; i < kSlotCount; ++i) {
        if (i > 0) oss << ",";
        oss << "{\"slot\":" << kSlots[i].slot
            << ",\"key\":" << Q(kSlots[i].key)
            << ",\"ready\":" << (g_slots[i].ready ? "true" : "false")
            << ",\"onNpu\":" << (g_slots[i].onNpu ? "true" : "false")
            << ",\"backend\":" << Q(g_slots[i].backend)
            << ",\"buildMs\":" << g_slots[i].buildMs
            << ",\"error\":" << Q(g_slots[i].error) << "}";
    }
    oss << "]}";
    return oss.str();
}

}  // namespace

extern "C" {

M7A_MSLITE_EXPORT int m7a_mslite_init(const char* models_dir, char* status_buf, int status_cap) {
    std::lock_guard<std::mutex> lk(g_mu);
    if (!models_dir || models_dir[0] == '\0') {
        g_lastError = "models_dir is empty";
        CopyStr(status_buf, status_cap, BuildStatusJsonLocked());
        return -1;
    }
    if (!EnsureMsLoaded()) {
        g_lastError = g_ms.loadErr;
        CopyStr(status_buf, status_cap, BuildStatusJsonLocked());
        return -2;
    }

    std::string dir(models_dir);
    while (dir.size() > 1 && dir.back() == '/') dir.pop_back();
    if (g_initialized && g_modelsDir == dir) {
        bool detReady = g_slots[0].ready || g_slots[1].ready;
        bool recReady = g_slots[2].ready || g_slots[3].ready || g_slots[4].ready;
        CopyStr(status_buf, status_cap, BuildStatusJsonLocked());
        return (detReady && recReady) ? 0 : -4;
    }

    ReleaseLocked();
    g_modelsDir = dir;
    g_lastError.clear();
    g_deviceName = DetectOnlineNpuName();
    if (!g_deviceName.empty()) {
        MSL_LOGI("detected online NPU backend: %{public}s", g_deviceName.c_str());
    } else {
        MSL_LOGW("no online NPU_* NNRt backend found; falling back to CPU FP32");
    }

    for (int i = 0; i < kSlotCount; ++i) {
        const SlotSpec& spec = kSlots[i];
        std::string fullPath = dir + "/" + spec.filename;
        std::ifstream fin(fullPath, std::ios::binary);
        if (!fin) {
            if (spec.optional) {
                continue;
            }
            g_slots[i].error = "missing file: " + std::string(spec.filename);
            MSL_LOGW("model missing: %{public}s", fullPath.c_str());
            continue;
        }
        fin.close();

        LoadedSlot loaded;
        if (!g_deviceName.empty() && TryBuildSlot(spec, fullPath, g_deviceName, true, loaded)) {
            g_slots[i] = loaded;
            MSL_LOGI("loaded %{public}s on %{public}s in %.1f ms",
                     spec.key, loaded.backend.c_str(), loaded.buildMs);
            continue;
        }
        if (!g_deviceName.empty()) {
            MSL_LOGW("NPU build failed for %{public}s (%{public}s); trying CPU FP32",
                     spec.key, loaded.error.c_str());
        }
        LoadedSlot cpuLoaded;
        if (TryBuildSlot(spec, fullPath, "", false, cpuLoaded)) {
            g_slots[i] = cpuLoaded;
            MSL_LOGI("loaded %{public}s on cpu_fp32 in %.1f ms", spec.key, cpuLoaded.buildMs);
        } else {
            g_slots[i].error = cpuLoaded.error;
            MSL_LOGE("failed to load %{public}s: %{public}s", spec.key, cpuLoaded.error.c_str());
        }
    }

    g_initialized = true;
    bool detReady = g_slots[0].ready || g_slots[1].ready;
    bool recReady = g_slots[2].ready || g_slots[3].ready || g_slots[4].ready;
    if (!detReady || !recReady) {
        g_lastError = "incomplete det/rec model set";
    }
    std::string status = BuildStatusJsonLocked();
    MSL_LOGI("init status: %{public}s", status.c_str());
    CopyStr(status_buf, status_cap, status);
    return (detReady && recReady) ? 0 : -4;
}

M7A_MSLITE_EXPORT int m7a_mslite_run(
    int slot,
    const float* in_ptr,
    size_t in_elems,
    float* out_ptr,
    size_t out_elems,
    char* err_buf,
    int err_cap) {
    std::lock_guard<std::mutex> lk(g_mu);
    if (slot < 0 || slot >= kRequiredSlotCount) {
        CopyStr(err_buf, err_cap, "invalid model slot");
        return -1;
    }
    if (!in_ptr || !out_ptr) {
        CopyStr(err_buf, err_cap, "null input or output buffer");
        return -2;
    }
    const SlotSpec& spec = kSlots[slot];
    LoadedSlot& loaded = g_slots[slot];
    if (!loaded.ready || !loaded.model || !g_ms.handle) {
        CopyStr(err_buf, err_cap, loaded.error.empty() ? "model slot not ready" : loaded.error);
        return -3;
    }
    if (in_elems != spec.inElems || out_elems != spec.outElems) {
        CopyStr(err_buf, err_cap, "tensor element count mismatch");
        return -4;
    }

    OH_AI_TensorHandleArray inputs = g_ms.modelGetInputs(loaded.model);
    OH_AI_TensorHandleArray outputs = g_ms.modelGetOutputs(loaded.model);
    if (inputs.handle_num == 0 || outputs.handle_num == 0) {
        CopyStr(err_buf, err_cap, "model returned empty IO arrays");
        return -5;
    }

    void* inDst = g_ms.tensorGetMutableData(inputs.handle_list[0]);
    if (!inDst) {
        CopyStr(err_buf, err_cap, "input tensor buffer is null");
        return -6;
    }
    std::memcpy(inDst, in_ptr, in_elems * sizeof(float));

    OH_AI_Status st = g_ms.modelPredict(loaded.model, inputs, &outputs, nullptr, nullptr);
    if (st != OH_AI_STATUS_SUCCESS) {
        std::ostringstream oss;
        oss << "OH_AI_ModelPredict failed (0x" << std::hex << static_cast<uint32_t>(st) << ")";
        CopyStr(err_buf, err_cap, oss.str());
        return -7;
    }

    const void* outSrc = g_ms.tensorGetData(outputs.handle_list[0]);
    if (!outSrc) {
        CopyStr(err_buf, err_cap, "output tensor buffer is null");
        return -8;
    }
    std::memcpy(out_ptr, outSrc, out_elems * sizeof(float));
    CopyStr(err_buf, err_cap, "");
    return 0;
}

M7A_MSLITE_EXPORT int m7a_mslite_run_det_u8(
    int slot,
    const uint8_t* bgr_ptr,
    int valid_h,
    int valid_w,
    float* out_ptr,
    size_t out_elems,
    char* err_buf,
    int err_cap) {
    std::lock_guard<std::mutex> lk(g_mu);
    if (slot < 0 || slot > 1) {
        CopyStr(err_buf, err_cap, "invalid det model slot");
        return -1;
    }
    if (!bgr_ptr || !out_ptr) {
        CopyStr(err_buf, err_cap, "null input or output buffer");
        return -2;
    }
    const SlotSpec& spec = kSlots[slot];
    LoadedSlot& loaded = g_slots[slot];
    if (!loaded.ready || !loaded.model || !g_ms.handle) {
        CopyStr(err_buf, err_cap, loaded.error.empty() ? "model slot not ready" : loaded.error);
        return -3;
    }
    if (valid_h <= 0 || valid_h > spec.height || valid_w <= 0 || valid_w > spec.width) {
        CopyStr(err_buf, err_cap, "invalid det valid dimensions");
        return -4;
    }
    const size_t wantOut = static_cast<size_t>(valid_h) * static_cast<size_t>(valid_w);
    if (out_elems != wantOut) {
        CopyStr(err_buf, err_cap, "det output element count mismatch");
        return -4;
    }

    OH_AI_TensorHandleArray inputs = g_ms.modelGetInputs(loaded.model);
    OH_AI_TensorHandleArray outputs = g_ms.modelGetOutputs(loaded.model);
    if (inputs.handle_num == 0 || outputs.handle_num == 0) {
        CopyStr(err_buf, err_cap, "model returned empty IO arrays");
        return -5;
    }
    void* inDst = g_ms.tensorGetMutableData(inputs.handle_list[0]);
    if (!inDst) {
        CopyStr(err_buf, err_cap, "input tensor buffer is null");
        return -6;
    }
    // Det letterbox normalizes uint8 zero canvas to -1.0f.
    FillNormalizedInputU8(bgr_ptr, valid_h, valid_w, spec.height, spec.width, -1.0f, static_cast<float*>(inDst));

    OH_AI_Status st = g_ms.modelPredict(loaded.model, inputs, &outputs, nullptr, nullptr);
    if (st != OH_AI_STATUS_SUCCESS) {
        std::ostringstream oss;
        oss << "OH_AI_ModelPredict failed (0x" << std::hex << static_cast<uint32_t>(st) << ")";
        CopyStr(err_buf, err_cap, oss.str());
        return -7;
    }

    const float* outSrc = static_cast<const float*>(g_ms.tensorGetData(outputs.handle_list[0]));
    if (!outSrc) {
        CopyStr(err_buf, err_cap, "output tensor buffer is null");
        return -8;
    }
    if (valid_w == spec.width) {
        std::memcpy(out_ptr, outSrc, wantOut * sizeof(float));
    } else {
        for (int y = 0; y < valid_h; ++y) {
            std::memcpy(
                out_ptr + static_cast<size_t>(y) * static_cast<size_t>(valid_w),
                outSrc + static_cast<size_t>(y) * static_cast<size_t>(spec.width),
                static_cast<size_t>(valid_w) * sizeof(float));
        }
    }
    CopyStr(err_buf, err_cap, "");
    return 0;
}

M7A_MSLITE_EXPORT int m7a_mslite_run_rec_u8(
    int slot,
    const uint8_t* bgr_ptr,
    int valid_h,
    int valid_w,
    int32_t* out_idx,
    float* out_prob,
    int out_steps,
    char* err_buf,
    int err_cap) {
    std::lock_guard<std::mutex> lk(g_mu);
    if (slot < 2 || slot >= kRequiredSlotCount) {
        CopyStr(err_buf, err_cap, "invalid rec model slot");
        return -1;
    }
    if (!bgr_ptr || !out_idx || !out_prob) {
        CopyStr(err_buf, err_cap, "null input or output buffer");
        return -2;
    }
    const SlotSpec& spec = kSlots[slot];
    LoadedSlot& loaded = g_slots[slot];
    if (!loaded.ready || !loaded.model || !g_ms.handle) {
        CopyStr(err_buf, err_cap, loaded.error.empty() ? "model slot not ready" : loaded.error);
        return -3;
    }
    const int expectedSteps = spec.width / 8;
    if (valid_h != kRecHeight || valid_w <= 0 || valid_w > spec.width || out_steps != expectedSteps) {
        CopyStr(err_buf, err_cap, "invalid rec valid dimensions or steps");
        return -4;
    }

    OH_AI_TensorHandleArray inputs = g_ms.modelGetInputs(loaded.model);
    OH_AI_TensorHandleArray outputs = g_ms.modelGetOutputs(loaded.model);
    if (inputs.handle_num == 0 || outputs.handle_num == 0) {
        CopyStr(err_buf, err_cap, "model returned empty IO arrays");
        return -5;
    }
    void* inDst = g_ms.tensorGetMutableData(inputs.handle_list[0]);
    if (!inDst) {
        CopyStr(err_buf, err_cap, "input tensor buffer is null");
        return -6;
    }
    // Rec pads right-side slack with 0.0f after normalization (matches prepare_rec_input).
    FillNormalizedInputU8(bgr_ptr, valid_h, valid_w, spec.height, spec.width, 0.0f, static_cast<float*>(inDst));

    OH_AI_Status st = g_ms.modelPredict(loaded.model, inputs, &outputs, nullptr, nullptr);
    if (st != OH_AI_STATUS_SUCCESS) {
        std::ostringstream oss;
        oss << "OH_AI_ModelPredict failed (0x" << std::hex << static_cast<uint32_t>(st) << ")";
        CopyStr(err_buf, err_cap, oss.str());
        return -7;
    }

    const float* outSrc = static_cast<const float*>(g_ms.tensorGetData(outputs.handle_list[0]));
    if (!outSrc) {
        CopyStr(err_buf, err_cap, "output tensor buffer is null");
        return -8;
    }
    for (int t = 0; t < out_steps; ++t) {
        const float* row = outSrc + static_cast<size_t>(t) * static_cast<size_t>(kRecVocabSize);
        int bestIdx = 0;
        float bestVal = row[0];
        for (int c = 1; c < kRecVocabSize; ++c) {
            const float v = row[c];
            if (v > bestVal) {
                bestVal = v;
                bestIdx = c;
            }
        }
        out_idx[t] = static_cast<int32_t>(bestIdx);
        out_prob[t] = bestVal;
    }
    CopyStr(err_buf, err_cap, "");
    return 0;
}

M7A_MSLITE_EXPORT int m7a_mslite_run_rec_batch_u8(
    int slot,
    const uint8_t* bgr_concat,
    const int32_t* valid_ws,
    int count,
    int32_t* out_idx,
    float* out_prob,
    int out_steps,
    char* err_buf,
    int err_cap) {
    std::lock_guard<std::mutex> lk(g_mu);
    if (slot < kRequiredSlotCount || slot >= kSlotCount) {
        CopyStr(err_buf, err_cap, "invalid batched rec model slot");
        return -1;
    }
    if (!bgr_concat || !valid_ws || !out_idx || !out_prob) {
        CopyStr(err_buf, err_cap, "null input or output buffer");
        return -2;
    }
    const SlotSpec& spec = kSlots[slot];
    LoadedSlot& loaded = g_slots[slot];
    if (!loaded.ready || !loaded.model || !g_ms.handle) {
        CopyStr(err_buf, err_cap, loaded.error.empty() ? "model slot not ready" : loaded.error);
        return -3;
    }
    const int expectedSteps = spec.width / 8;
    if (count <= 0 || count > spec.batch || out_steps != expectedSteps) {
        CopyStr(err_buf, err_cap, "invalid batch count or steps");
        return -4;
    }
    for (int b = 0; b < count; ++b) {
        if (valid_ws[b] <= 0 || valid_ws[b] > spec.width) {
            CopyStr(err_buf, err_cap, "invalid valid_w in batch");
            return -4;
        }
    }

    OH_AI_TensorHandleArray inputs = g_ms.modelGetInputs(loaded.model);
    OH_AI_TensorHandleArray outputs = g_ms.modelGetOutputs(loaded.model);
    if (inputs.handle_num == 0 || outputs.handle_num == 0) {
        CopyStr(err_buf, err_cap, "model returned empty IO arrays");
        return -5;
    }
    float* inDst = static_cast<float*>(g_ms.tensorGetMutableData(inputs.handle_list[0]));
    if (!inDst) {
        CopyStr(err_buf, err_cap, "input tensor buffer is null");
        return -6;
    }

    const size_t singleInElems = 3u * static_cast<size_t>(spec.height) * static_cast<size_t>(spec.width);
    const uint8_t* cursor = bgr_concat;
    for (int b = 0; b < count; ++b) {
        const int vw = valid_ws[b];
        FillNormalizedInputU8(cursor, spec.height, vw, spec.height, spec.width, 0.0f,
                              inDst + static_cast<size_t>(b) * singleInElems);
        cursor += static_cast<size_t>(spec.height) * static_cast<size_t>(vw) * 3u;
    }
    if (count < spec.batch) {
        const size_t filled = static_cast<size_t>(count) * singleInElems;
        std::fill_n(inDst + filled, spec.inElems - filled, 0.0f);
    }

    OH_AI_Status st = g_ms.modelPredict(loaded.model, inputs, &outputs, nullptr, nullptr);
    if (st != OH_AI_STATUS_SUCCESS) {
        std::ostringstream oss;
        oss << "OH_AI_ModelPredict failed (0x" << std::hex << static_cast<uint32_t>(st) << ")";
        CopyStr(err_buf, err_cap, oss.str());
        return -7;
    }

    const float* outSrc = static_cast<const float*>(g_ms.tensorGetData(outputs.handle_list[0]));
    if (!outSrc) {
        CopyStr(err_buf, err_cap, "output tensor buffer is null");
        return -8;
    }
    const size_t batchOutStride = static_cast<size_t>(out_steps) * static_cast<size_t>(kRecVocabSize);
    for (int b = 0; b < count; ++b) {
        const float* itemOut = outSrc + static_cast<size_t>(b) * batchOutStride;
        int32_t* dstIdx = out_idx + static_cast<size_t>(b) * static_cast<size_t>(out_steps);
        float* dstProb = out_prob + static_cast<size_t>(b) * static_cast<size_t>(out_steps);
        for (int t = 0; t < out_steps; ++t) {
            const float* row = itemOut + static_cast<size_t>(t) * static_cast<size_t>(kRecVocabSize);
            int bestIdx = 0;
            float bestVal = row[0];
            for (int c = 1; c < kRecVocabSize; ++c) {
                const float v = row[c];
                if (v > bestVal) {
                    bestVal = v;
                    bestIdx = c;
                }
            }
            dstIdx[t] = static_cast<int32_t>(bestIdx);
            dstProb[t] = bestVal;
        }
    }
    CopyStr(err_buf, err_cap, "");
    return 0;
}

M7A_MSLITE_EXPORT int m7a_mslite_status(char* status_buf, int status_cap) {
    std::lock_guard<std::mutex> lk(g_mu);
    CopyStr(status_buf, status_cap, BuildStatusJsonLocked());
    return 0;
}

M7A_MSLITE_EXPORT void m7a_mslite_release(void) {
    std::lock_guard<std::mutex> lk(g_mu);
    ReleaseLocked();
    MSL_LOGI("released all MindSpore Lite OCR models");
}

}  // extern "C"
