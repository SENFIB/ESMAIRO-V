package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"os"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	writer := newResponseWriter(json.NewEncoder(os.Stdout))
	engine := newPlatformEngine(func(event string, state map[string]any, stats map[string]any) {
		_ = writer.event(event, state, stats)
	})
	defer engine.Close()

	scanner := bufio.NewScanner(os.Stdin)
	scanner.Buffer(make([]byte, 4096), 16*1024*1024)
	for scanner.Scan() {
		var command Command
		if err := json.Unmarshal(scanner.Bytes(), &command); err != nil {
			if err := writer.write(Response{OK: false, Error: "invalid JSON command: " + err.Error()}); err != nil {
				return err
			}
			continue
		}
		result, err := execute(command, engine)
		response := Response{ID: command.ID, OK: err == nil, Result: result}
		if err != nil {
			response.OK = false
			response.Error = err.Error()
			response.Result = nil
		}
		if writeErr := writer.write(response); writeErr != nil {
			return writeErr
		}
	}
	if err := scanner.Err(); err != nil {
		return fmt.Errorf("reading native commands: %w", err)
	}
	return nil
}
