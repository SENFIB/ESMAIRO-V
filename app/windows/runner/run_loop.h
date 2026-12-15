#ifndef RUNNER_RUN_LOOP_H_
#define RUNNER_RUN_LOOP_H_

#include <windows.h>

#include <functional>
#include <stack>

 class RunLoop {
 public:
  RunLoop();
  ~RunLoop();

  void Run();
  void RegisterQuitHandler(std::function<void()> quit_handler);
  void Quit();

 private:
  void WaitForEvent(DWORD milliseconds);
  void ProcessEvents();
  std::stack<std::function<void()>> quit_handlers_;
};

#endif  // RUNNER_RUN_LOOP_H_
