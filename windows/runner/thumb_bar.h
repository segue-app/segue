#ifndef RUNNER_THUMB_BAR_H_
#define RUNNER_THUMB_BAR_H_

#include <windows.h>
#include <shobjidl.h>

#include <functional>
#include <string>

// Previous, play/pause and next under the window's preview when the mouse
// rests on Segue in the taskbar, as music players have there.
class ThumbBar {
 public:
  // [on_click] gets "previous", "playPause" or "next".
  ThumbBar(HWND window, std::function<void(const std::string&)> on_click);
  ~ThumbBar();

  // The message Explorer sends once the taskbar button exists (and again
  // if Explorer restarts): the buttons can only be added after it.
  UINT created_message() const { return created_message_; }
  void OnTaskbarButtonCreated();

  // WM_COMMAND from a button; true when it was one of ours.
  bool OnCommand(WPARAM wparam);

  void SetPlaying(bool playing);

 private:
  void Update();

  HWND window_;
  std::function<void(const std::string&)> on_click_;
  UINT created_message_;
  ITaskbarList3* taskbar_ = nullptr;
  bool added_ = false;
  bool playing_ = false;
  HICON previous_ = nullptr, play_ = nullptr, pause_ = nullptr,
        next_ = nullptr;
};

#endif  // RUNNER_THUMB_BAR_H_
