#include "../state_event_buffer.h"

#include <iostream>
#include <string>
#include <vector>

namespace {

int failures = 0;

void Check(bool condition, const char* description) {
  if (!condition) {
    std::cerr << "FAILED: " << description << '\n';
    ++failures;
  }
}

}  // namespace

int main() {
  esmairo::StateEventBuffer<std::string> events;
  Check(events.InitialState("disconnected") == "disconnected",
        "an empty buffer uses the disconnected baseline");

  events.Append("connecting");
  events.Append("authenticating");
  events.Append("connected");
  Check(events.InitialState("disconnected") == "disconnected",
        "pending transitions retain the listener baseline");
  const std::vector<std::string> expected{
      "connecting", "authenticating", "connected"};
  Check(events.TakePending() == expected,
        "listener attachment replays every transition in order");
  Check(events.TakePending().empty(),
        "a drained buffer does not replay transitions twice");
  Check(events.InitialState("disconnected") == "connected",
        "the last state is retained after a drain");

  events.Append("reconnecting");
  events.Append("disconnected");
  Check(events.InitialState("disconnected") == "disconnected",
        "a new pending sequence starts from the baseline");
  const std::vector<std::string> reconnect_expected{
      "reconnecting", "disconnected"};
  Check(events.TakePending() == reconnect_expected,
        "a later sequence retains its own ordering");
  Check(events.InitialState("disconnected") == "disconnected",
        "the latest terminal state is available to a later listener");

  return failures == 0 ? 0 : 1;
}
