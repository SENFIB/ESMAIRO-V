#pragma once

#include <mutex>
#include <optional>
#include <utility>
#include <vector>

namespace esmairo {

// Retains native state transitions until Flutter attaches an EventChannel
// listener. InitialState supplies a baseline while transitions are pending;
// TakePending returns those transitions in their original order.
template <typename State>
class StateEventBuffer {
 public:
  void Append(State state) {
    std::lock_guard<std::mutex> lock(mutex_);
    latest_ = state;
    pending_.push_back(std::move(state));
  }

  State InitialState(const State& baseline) const {
    std::lock_guard<std::mutex> lock(mutex_);
    if (pending_.empty() && latest_.has_value()) return *latest_;
    return baseline;
  }

  std::vector<State> TakePending() {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<State> events;
    events.swap(pending_);
    return events;
  }

 private:
  mutable std::mutex mutex_;
  std::optional<State> latest_;
  std::vector<State> pending_;
};

}  // namespace esmairo
