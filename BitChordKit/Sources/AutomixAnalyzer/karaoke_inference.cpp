// Karaoke-only ONNX options and borrowed tensors. Automix keeps its own session policy.
#include <KaraokeInference.h>
#include <onnxruntime/onnxruntime_cxx_api.h>
#include <array>
#include <atomic>
#include <os/log.h>

namespace {
Ort::SessionOptions karaokeOptions() {
    Ort::SessionOptions options;
    options.SetIntraOpNumThreads(2);
    options.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
    // Do not retain the largest temporary tensors or reserve a second memory pattern.
    options.DisableCpuMemArena();
    options.DisableMemPattern();
    return options;
}
}

struct BCKaraokeSession {
    Ort::Env env{ORT_LOGGING_LEVEL_WARNING, "Karaoke"};
    Ort::Session session;
    Ort::AllocatorWithDefaultOptions allocator;
    Ort::AllocatedStringPtr inputName, outputName;
    std::array<int64_t, 4> shape;
    size_t outputs;
    Ort::Value output{nullptr};

    BCKaraokeSession(const char *path, bool light)
        : session(env, path, karaokeOptions()),
          inputName(session.GetInputNameAllocated(0, allocator)),
          outputName(session.GetOutputNameAllocated(0, allocator)),
          shape{1, light ? 2 : 4, 2049, light ? 960 : 338},
          outputs(light ? 1 : 4) {}
};

BCKaraokeSession *bc_karaoke_open(const char *path, bool vocalsOnly) {
    try {
        return new BCKaraokeSession(path, vocalsOnly);
    } catch (const std::exception &error) {
        os_log_error(OS_LOG_DEFAULT, "Karaoke graph unavailable: %{private}s", error.what());
        return nullptr;
    }
}

void bc_karaoke_close(BCKaraokeSession *session) { delete session; }
void bc_karaoke_clear(BCKaraokeSession *session) { session->output = Ort::Value{nullptr}; }

struct BCKaraokePass {
    Ort::RunOptions options;
    std::atomic_bool cancelled{false};
};

BCKaraokePass *bc_karaoke_pass_create(void) {
    try {
        return new BCKaraokePass();
    } catch (const std::exception &error) {
        os_log_error(OS_LOG_DEFAULT, "Karaoke run options unavailable: %{private}s", error.what());
        return nullptr;
    }
}

void bc_karaoke_pass_cancel(BCKaraokePass *pass) {
    if (pass->cancelled.exchange(true)) return;
    try {
        pass->options.SetTerminate();
    } catch (const std::exception &error) {
        os_log_error(OS_LOG_DEFAULT, "Karaoke cancellation failed: %{private}s", error.what());
    }
}

bool bc_karaoke_pass_cancelled(const BCKaraokePass *pass) { return pass->cancelled.load(); }
void bc_karaoke_pass_destroy(BCKaraokePass *pass) { delete pass; }

const float *bc_karaoke_run(BCKaraokeSession *s, float *input, size_t count, BCKaraokePass *pass) {
    try {
        if (count != size_t(s->shape[1] * s->shape[2] * s->shape[3])) return nullptr;
        auto memory = Ort::MemoryInfo::CreateCpu(OrtDeviceAllocator, OrtMemTypeDefault);
        auto tensor = Ort::Value::CreateTensor<float>(memory, input, count, s->shape.data(), s->shape.size());
        const char *in = s->inputName.get(), *out = s->outputName.get();
        auto result = s->session.Run(pass->options, &in, &tensor, 1, &out, 1);
        auto info = result.front().GetTensorTypeAndShapeInfo();
        if (info.GetElementType() != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT ||
            info.GetElementCount() != count * s->outputs) return nullptr;
        s->output = std::move(result.front());
        return s->output.GetTensorData<float>();
    } catch (const std::exception &error) {
        if (pass->cancelled.load()) return nullptr;
        os_log_error(OS_LOG_DEFAULT, "Karaoke inference failed: %{private}s", error.what());
        return nullptr;
    }
}
