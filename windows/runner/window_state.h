#ifndef RUNNER_WINDOW_STATE_H_
#define RUNNER_WINDOW_STATE_H_

#include <windows.h>

// Remembers where the main window and the desktop-pet window were, in
// %LOCALAPPDATA%\ai_girlfriend\window.ini (physical pixels).
namespace window_state {

struct Placement {
  RECT rect{};
  bool maximized = false;
};

// Both return false when nothing usable was saved, for example because the
// monitor the window was on is no longer connected.
bool LoadMain(Placement* placement);
bool LoadPet(POINT* position, int width, int height);

void SaveMain(const Placement& placement);
void SavePet(POINT position);

// Posted by a second start of the app: "come to the front, you are already
// running".
UINT ShowMessage();

}  // namespace window_state

#endif  // RUNNER_WINDOW_STATE_H_
