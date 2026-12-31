// Records only the sound of one process and everything it started (Windows 10 2004+).
//   app_audio.exe <pid> <out.wav> <stop-file>
// Writes 48 kHz stereo 16-bit; prints "started <unix ms>" when the first block arrives.
// Silence is written as silence, so the file stays in step with the clock.
#include <windows.h>
#include <audioclient.h>
#include <audioclientactivationparams.h>
#include <mmdeviceapi.h>
#include <wrl/implements.h>
#include <chrono>
#include <cstdio>
#include <vector>
using namespace Microsoft::WRL;

struct Handler : RuntimeClass<RuntimeClassFlags<ClassicCom>, FtmBase, IActivateAudioInterfaceCompletionHandler> {
  HANDLE done = CreateEvent(nullptr, FALSE, FALSE, nullptr);
  HRESULT result = E_FAIL;
  ComPtr<IAudioClient> client;
  STDMETHOD(ActivateCompleted)(IActivateAudioInterfaceAsyncOperation* op) override {
    ComPtr<IUnknown> unknown;
    HRESULT hr = op->GetActivateResult(&result, &unknown);
    if (FAILED(hr)) result = hr;
    if (SUCCEEDED(result)) result = unknown.As(&client);
    SetEvent(done);
    return S_OK;
  }
};

static long long now_ms() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::system_clock::now().time_since_epoch()).count();
}

int wmain(int argc, wchar_t** argv) {
  if (argc < 4) return 2;
  CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  AUDIOCLIENT_ACTIVATION_PARAMS params = {};
  params.ActivationType = AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK;
  params.ProcessLoopbackParams.TargetProcessId = _wtoi(argv[1]);
  params.ProcessLoopbackParams.ProcessLoopbackMode = PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE;
  PROPVARIANT prop = {};
  prop.vt = VT_BLOB;
  prop.blob.cbSize = sizeof(params);
  prop.blob.pBlobData = reinterpret_cast<BYTE*>(&params);
  auto handler = Make<Handler>();
  ComPtr<IActivateAudioInterfaceAsyncOperation> op;
  HRESULT hr = ActivateAudioInterfaceAsync(VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK, __uuidof(IAudioClient), &prop, handler.Get(), &op);
  if (FAILED(hr)) { printf("activate %08lx\n", hr); return 1; }
  WaitForSingleObject(handler->done, 5000);
  if (FAILED(handler->result)) { printf("result %08lx\n", handler->result); return 1; }

  WAVEFORMATEX fmt = {WAVE_FORMAT_PCM, 2, 48000, 48000 * 4, 4, 16, 0};
  hr = handler->client->Initialize(AUDCLNT_SHAREMODE_SHARED,
      AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_EVENTCALLBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM, 2000000, 0, &fmt, nullptr);
  if (FAILED(hr)) { printf("init %08lx\n", hr); return 1; }
  HANDLE ready = CreateEvent(nullptr, FALSE, FALSE, nullptr);
  handler->client->SetEventHandle(ready);
  ComPtr<IAudioCaptureClient> capture;
  handler->client->GetService(IID_PPV_ARGS(&capture));
  FILE* out = _wfopen(argv[2], L"wb");
  if (!out) return 1;
  std::vector<char> header(44, 0);
  fwrite(header.data(), 1, 44, out);
  unsigned long long frames = 0;
  handler->client->Start();
  const long long from = now_ms();
  printf("started %lld\n", from);
  fflush(stdout);
  auto fill = [&](unsigned long long until) {
    static const std::vector<char> zero(48000 * 4, 0);
    while (frames < until) {
      unsigned long long n = min(until - frames, 48000ull);
      fwrite(zero.data(), 4, (size_t)n, out);
      frames += n;
    }
  };
  while (GetFileAttributesW(argv[3]) == INVALID_FILE_ATTRIBUTES) {
    WaitForSingleObject(ready, 100);
    UINT32 packet = 0;
    while (SUCCEEDED(capture->GetNextPacketSize(&packet)) && packet) {
      BYTE* data; UINT32 n; DWORD flags;
      if (FAILED(capture->GetBuffer(&data, &n, &flags, nullptr, nullptr))) break;
      // A gap (nothing was playing): catch up with the clock first
      const unsigned long long clock = (now_ms() - from) * 48ull;
      if (clock > frames + n + 4800) fill(clock - n);
      if (flags & AUDCLNT_BUFFERFLAGS_SILENT) fill(frames + n);
      else { fwrite(data, 4, n, out); frames += n; }
      capture->ReleaseBuffer(n);
    }
  }
  fill((now_ms() - from) * 48ull);
  handler->client->Stop();
  const DWORD bytes = (DWORD)(frames * 4), riff = bytes + 36, sixteen = 16;
  rewind(out);
  fwrite("RIFF", 1, 4, out); fwrite(&riff, 4, 1, out); fwrite("WAVEfmt ", 1, 8, out);
  fwrite(&sixteen, 4, 1, out); fwrite(&fmt, 16, 1, out); fwrite("data", 1, 4, out); fwrite(&bytes, 4, 1, out);
  fclose(out);
  return 0;
}
