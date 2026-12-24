#include "silero_vad.h"

#include <onnxruntime_c_api.h>

#include <algorithm>
#include <array>
#include <string>

namespace {

using GetApiBaseFn = const OrtApiBase*(ORT_API_CALL*)();

std::wstring ExecutableDir() {
  wchar_t path[MAX_PATH * 2];
  const DWORD len =
      GetModuleFileNameW(nullptr, path, static_cast<DWORD>(sizeof(path) / sizeof(path[0])));
  if (len == 0) {
    return std::wstring();
  }
  std::wstring full(path, len);
  const size_t slash = full.find_last_of(L"\\/");
  return slash == std::wstring::npos ? std::wstring() : full.substr(0, slash);
}

bool CheckOrt(const OrtApi* ort, OrtStatus* status) {
  if (!status) {
    return true;
  }
  ort->ReleaseStatus(status);
  return false;
}

}  // namespace

SileroVad::~SileroVad() {
  Shutdown();
}

bool SileroVad::Init() {
  if (initialized_) {
    return true;
  }
  const std::wstring exe_dir = ExecutableDir();
  if (exe_dir.empty()) {
    return false;
  }
  const std::wstring dll_path = exe_dir + L"\\onnxruntime.dll";
  ort_module_ = LoadLibraryW(dll_path.c_str());
  if (!ort_module_) {
    ort_module_ = LoadLibraryW(L"onnxruntime.dll");
  }
  if (!ort_module_) {
    return false;
  }

  const auto get_api_base = reinterpret_cast<GetApiBaseFn>(
      GetProcAddress(ort_module_, "OrtGetApiBase"));
  if (!get_api_base) {
    Shutdown();
    return false;
  }
  const OrtApiBase* api_base = get_api_base();
  if (!api_base) {
    Shutdown();
    return false;
  }
  ort_ = api_base->GetApi(ORT_API_VERSION);
  if (!ort_) {
    Shutdown();
    return false;
  }

  if (!CheckOrt(ort_,
                ort_->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "SileroVad", &env_))) {
    Shutdown();
    return false;
  }
  if (!CheckOrt(ort_, ort_->CreateSessionOptions(&session_opts_))) {
    Shutdown();
    return false;
  }
  CheckOrt(ort_, ort_->SetIntraOpNumThreads(session_opts_, 1));
  CheckOrt(ort_, ort_->SetInterOpNumThreads(session_opts_, 1));
  CheckOrt(ort_,
           ort_->SetSessionGraphOptimizationLevel(session_opts_, ORT_ENABLE_ALL));

  const std::wstring model_path =
      exe_dir + L"\\data\\flutter_assets\\assets\\models\\vad\\silero_vad.onnx";
  if (!CheckOrt(ort_,
                ort_->CreateSession(env_, model_path.c_str(), session_opts_,
                                    &session_))) {
    Shutdown();
    return false;
  }
  if (!CheckOrt(ort_,
                ort_->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault,
                                          &mem_info_))) {
    Shutdown();
    return false;
  }

  context_.assign(kContextSamples, 0.0f);
  state_.assign(kStateSize, 0.0f);
  pending_.clear();
  initialized_ = true;
  return true;
}

void SileroVad::Shutdown() {
  initialized_ = false;
  if (ort_) {
    if (mem_info_) {
      ort_->ReleaseMemoryInfo(mem_info_);
      mem_info_ = nullptr;
    }
    if (session_) {
      ort_->ReleaseSession(session_);
      session_ = nullptr;
    }
    if (session_opts_) {
      ort_->ReleaseSessionOptions(session_opts_);
      session_opts_ = nullptr;
    }
    if (env_) {
      ort_->ReleaseEnv(env_);
      env_ = nullptr;
    }
    ort_ = nullptr;
  }
  if (ort_module_) {
    FreeLibrary(ort_module_);
    ort_module_ = nullptr;
  }
  pending_.clear();
  context_.clear();
  state_.clear();
}

void SileroVad::Reset() {
  pending_.clear();
  context_.assign(kContextSamples, 0.0f);
  state_.assign(kStateSize, 0.0f);
}

std::optional<float> SileroVad::ProcessPcm16(const int16_t* samples,
                                             size_t count) {
  if (!initialized_ || !samples || count == 0) {
    return std::nullopt;
  }
  pending_.reserve(pending_.size() + count);
  for (size_t i = 0; i < count; ++i) {
    pending_.push_back(static_cast<float>(samples[i]) / 32768.0f);
  }
  std::optional<float> max_prob;
  size_t offset = 0;
  while (pending_.size() - offset >= kWindowSamples) {
    const auto prob = RunWindow(pending_.data() + offset);
    if (prob.has_value()) {
      max_prob = max_prob.has_value() ? std::max(*max_prob, *prob) : *prob;
    }
    offset += kWindowSamples;
  }
  if (offset > 0) {
    pending_.erase(pending_.begin(), pending_.begin() + static_cast<ptrdiff_t>(offset));
  }
  return max_prob;
}

std::optional<float> SileroVad::RunWindow(const float* frame512) {
  if (!initialized_ || !ort_ || !session_ || !mem_info_) {
    return std::nullopt;
  }

  // Silero VAD v5 prepends 64 context samples from the previous 512-sample frame.
  std::array<float, kContextSamples + kWindowSamples> input_buf{};
  std::copy(context_.begin(), context_.end(), input_buf.begin());
  std::copy(frame512, frame512 + kWindowSamples,
            input_buf.begin() + kContextSamples);
  std::copy(frame512 + (kWindowSamples - kContextSamples),
            frame512 + kWindowSamples, context_.begin());

  const std::array<int64_t, 2> input_shape{
      1, static_cast<int64_t>(input_buf.size())};
  const std::array<int64_t, 3> state_shape{2, 1, 128};
  int64_t sr_val = 16000;

  OrtValue* in_input = nullptr;
  OrtValue* in_state = nullptr;
  OrtValue* in_sr = nullptr;
  if (!CheckOrt(ort_,
                ort_->CreateTensorWithDataAsOrtValue(
                    mem_info_, input_buf.data(),
                    input_buf.size() * sizeof(float), input_shape.data(),
                    input_shape.size(), ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
                    &in_input))) {
    return std::nullopt;
  }
  if (!CheckOrt(ort_,
                ort_->CreateTensorWithDataAsOrtValue(
                    mem_info_, state_.data(), state_.size() * sizeof(float),
                    state_shape.data(), state_shape.size(),
                    ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &in_state))) {
    ort_->ReleaseValue(in_input);
    return std::nullopt;
  }
  if (!CheckOrt(ort_,
                ort_->CreateTensorWithDataAsOrtValue(
                    mem_info_, &sr_val, sizeof(int64_t), nullptr, 0,
                    ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &in_sr))) {
    ort_->ReleaseValue(in_input);
    ort_->ReleaseValue(in_state);
    return std::nullopt;
  }

  const char* input_names[] = {"input", "state", "sr"};
  const char* output_names[] = {"output", "stateN"};
  const OrtValue* inputs[] = {in_input, in_state, in_sr};
  OrtValue* outputs[] = {nullptr, nullptr};

  const bool ok = CheckOrt(
      ort_, ort_->Run(session_, nullptr, input_names, inputs, 3, output_names,
                      2, outputs));

  ort_->ReleaseValue(in_input);
  ort_->ReleaseValue(in_state);
  ort_->ReleaseValue(in_sr);

  std::optional<float> prob;
  if (ok && outputs[0] && outputs[1]) {
    float* out_data = nullptr;
    float* next_state = nullptr;
    if (CheckOrt(ort_, ort_->GetTensorMutableData(
                           outputs[0], reinterpret_cast<void**>(&out_data))) &&
        out_data) {
      prob = std::clamp(out_data[0], 0.0f, 1.0f);
    }
    if (CheckOrt(ort_, ort_->GetTensorMutableData(
                           outputs[1], reinterpret_cast<void**>(&next_state))) &&
        next_state) {
      std::copy(next_state, next_state + kStateSize, state_.begin());
    }
  }
  if (outputs[0]) {
    ort_->ReleaseValue(outputs[0]);
  }
  if (outputs[1]) {
    ort_->ReleaseValue(outputs[1]);
  }
  return prob;
}
