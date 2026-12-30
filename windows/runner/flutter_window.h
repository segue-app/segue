#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/event_channel.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "system_audio.h"
#include "thumb_bar.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetUpSystemAudio();
  void SetUpWindowMethods();

  // Borderless full screen (F): the window covers its monitor with no
  // frame, and Alt+Tab still switches away. Returns the new state.
  bool ToggleFullScreen();
  bool full_screen_ = false;
  LONG_PTR saved_style_ = 0;
  WINDOWPLACEMENT saved_place_ = {sizeof(WINDOWPLACEMENT)};

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // "Что играет?": the sound of this computer (see SystemAudio).
  std::unique_ptr<SystemAudio> system_audio_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> audio_methods_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> audio_events_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> audio_sink_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_methods_;

  // Previous / play / next on the taskbar preview.
  std::unique_ptr<ThumbBar> thumb_bar_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
