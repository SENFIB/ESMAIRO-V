#ifndef RUNNER_WIN32_WINDOW_H_
#define RUNNER_WIN32_WINDOW_H_

#include <windows.h>
#include <functional>
#include <memory>
#include <string>

class Win32Window {
 public:
  struct Point {
    unsigned int x = 0;
    unsigned int y = 0;
    Point(unsigned int x, unsigned int y) : x(x), y(y) {}
  };
  struct Size {
    unsigned int width = 0;
    unsigned int height = 0;
    Size(unsigned int width, unsigned int height) : width(width), height(height) {}
  };

  Win32Window();
  ~Win32Window();

  bool Create(const std::wstring& title, const Point& origin, const Size& size);
  void Destroy();
  HWND GetHandle();
  unsigned int GetWidth() const { return current_width_; }
  unsigned int GetHeight() const { return current_height_; }
  void SetChildContent(HWND content);
  void SetQuitOnClose(bool quit_on_close);
  void DestroyChildWindows();

  int ProcessMessage();
  bool GetQuitOnClose();
  virtual bool OnCreate() = 0;
  virtual void OnDestroy() = 0;
  virtual LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                                LPARAM const lparam) noexcept = 0;

 protected:
  void SetWindowStyle(long style);
  void SizeConstraints();  // Not used in this trimmed template.

 private:
  friend class WindowClassRegistry;
  static LRESULT CALLBACK WndProc(HWND const window, UINT const message, WPARAM const wparam,
                                  LPARAM const lparam) noexcept;
  void RegisterWindowClass();
  void OnClose();

  static constexpr const wchar_t* kClassName = L"ESMAIRO_FLUTTER_WINDOW";
  HWND window_handle_ = nullptr;
  HWND child_content_ = nullptr;
  bool quit_on_close_ = false;
  unsigned int minimum_width_ = 0;
  unsigned int minimum_height_ = 0;
  unsigned int current_width_ = 0;
  unsigned int current_height_ = 0;
};

#endif  // RUNNER_WIN32_WINDOW_H_
