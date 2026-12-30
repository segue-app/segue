#include "thumb_bar.h"

#include <vector>

namespace {

constexpr UINT kPrevious = 0x5E01;
constexpr UINT kPlayPause = 0x5E02;
constexpr UINT kNext = 0x5E03;

enum class Glyph { kPrevious, kPlay, kPause, kNext };

// A white glyph on a clear square, drawn here so the runner needs no icon
// files: GDI fills the shapes, then every lit pixel is made opaque.
HICON MakeIcon(Glyph glyph, int size) {
  BITMAPV5HEADER header = {};
  header.bV5Size = sizeof(header);
  header.bV5Width = size;
  header.bV5Height = -size;  // top-down
  header.bV5Planes = 1;
  header.bV5BitCount = 32;
  header.bV5Compression = BI_BITFIELDS;
  header.bV5RedMask = 0x00FF0000;
  header.bV5GreenMask = 0x0000FF00;
  header.bV5BlueMask = 0x000000FF;
  header.bV5AlphaMask = 0xFF000000;
  void* bits = nullptr;
  HDC screen = GetDC(nullptr);
  HBITMAP color = CreateDIBSection(screen, reinterpret_cast<BITMAPINFO*>(&header),
                                   DIB_RGB_COLORS, &bits, nullptr, 0);
  HDC dc = CreateCompatibleDC(screen);
  ReleaseDC(nullptr, screen);
  if (!color || !dc) {
    if (color) DeleteObject(color);
    if (dc) DeleteDC(dc);
    return nullptr;
  }
  HGDIOBJ old_bitmap = SelectObject(dc, color);
  HBRUSH white = CreateSolidBrush(RGB(255, 255, 255));
  HGDIOBJ old_brush = SelectObject(dc, white);
  HGDIOBJ old_pen = SelectObject(dc, GetStockObject(NULL_PEN));

  const int s = size;
  const int pad = s / 6;
  const int top = pad, bottom = s - pad, mid = s / 2;
  auto bar = [&](int left, int right) {
    RECT r = {left, top, right, bottom};
    FillRect(dc, &r, white);
  };
  auto triangle = [&](int from, int to) {  // pointing from -> to
    POINT p[3] = {{from, top}, {from, bottom}, {to, mid}};
    Polygon(dc, p, 3);
  };
  const int bar_w = (s / 8 > 1) ? s / 8 : 2;
  switch (glyph) {
    case Glyph::kPlay:
      triangle(pad + s / 10, s - pad);
      break;
    case Glyph::kPause:
      bar(pad + s / 12, pad + s / 12 + bar_w + 1);
      bar(s - pad - s / 12 - bar_w - 1, s - pad - s / 12);
      break;
    case Glyph::kPrevious:
      bar(pad, pad + bar_w);
      triangle(s - pad, pad + bar_w);
      break;
    case Glyph::kNext:
      triangle(pad, s - pad - bar_w);
      bar(s - pad - bar_w, s - pad);
      break;
  }
  GdiFlush();
  auto* px = static_cast<DWORD*>(bits);
  for (int i = 0; i < s * s; i++) {
    px[i] = (px[i] & 0x00FFFFFF) ? 0xFFFFFFFF : 0;
  }

  SelectObject(dc, old_pen);
  SelectObject(dc, old_brush);
  SelectObject(dc, old_bitmap);
  DeleteObject(white);
  DeleteDC(dc);

  HBITMAP mask = CreateBitmap(s, s, 1, 1, nullptr);
  ICONINFO info = {};
  info.fIcon = TRUE;
  info.hbmColor = color;
  info.hbmMask = mask;
  HICON icon = CreateIconIndirect(&info);
  DeleteObject(color);
  DeleteObject(mask);
  return icon;
}

}  // namespace

ThumbBar::ThumbBar(HWND window,
                   std::function<void(const std::string&)> on_click)
    : window_(window),
      on_click_(std::move(on_click)),
      created_message_(RegisterWindowMessage(L"TaskbarButtonCreated")) {
  const int size = GetSystemMetrics(SM_CXSMICON);
  previous_ = MakeIcon(Glyph::kPrevious, size);
  play_ = MakeIcon(Glyph::kPlay, size);
  pause_ = MakeIcon(Glyph::kPause, size);
  next_ = MakeIcon(Glyph::kNext, size);
}

ThumbBar::~ThumbBar() {
  if (taskbar_) taskbar_->Release();
  for (HICON icon : {previous_, play_, pause_, next_}) {
    if (icon) DestroyIcon(icon);
  }
}

void ThumbBar::OnTaskbarButtonCreated() {
  if (!taskbar_) {
    if (FAILED(CoCreateInstance(CLSID_TaskbarList, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&taskbar_))) ||
        FAILED(taskbar_->HrInit())) {
      if (taskbar_) taskbar_->Release();
      taskbar_ = nullptr;
      return;
    }
  }
  THUMBBUTTON buttons[3] = {};
  const UINT ids[3] = {kPrevious, kPlayPause, kNext};
  const wchar_t* tips[3] = {L"Previous", L"Play", L"Next"};
  const HICON icons[3] = {previous_, playing_ ? pause_ : play_, next_};
  for (int i = 0; i < 3; i++) {
    buttons[i].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[i].iId = ids[i];
    buttons[i].hIcon = icons[i];
    buttons[i].dwFlags = THBF_ENABLED;
    wcsncpy_s(buttons[i].szTip, tips[i], _TRUNCATE);
  }
  // Explorer restarted: the buttons are gone with the old button, and
  // adding them again is what it expects.
  added_ = SUCCEEDED(taskbar_->ThumbBarAddButtons(window_, 3, buttons));
  if (added_) Update();
}

bool ThumbBar::OnCommand(WPARAM wparam) {
  if (HIWORD(wparam) != THBN_CLICKED) return false;
  switch (LOWORD(wparam)) {
    case kPrevious:
      on_click_("previous");
      return true;
    case kPlayPause:
      on_click_("playPause");
      return true;
    case kNext:
      on_click_("next");
      return true;
  }
  return false;
}

void ThumbBar::SetPlaying(bool playing) {
  if (playing == playing_) return;
  playing_ = playing;
  Update();
}

void ThumbBar::Update() {
  if (!taskbar_ || !added_) return;
  THUMBBUTTON button = {};
  button.dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  button.iId = kPlayPause;
  button.hIcon = playing_ ? pause_ : play_;
  button.dwFlags = THBF_ENABLED;
  wcsncpy_s(button.szTip, playing_ ? L"Pause" : L"Play", _TRUNCATE);
  taskbar_->ThumbBarUpdateButtons(window_, 1, &button);
}
