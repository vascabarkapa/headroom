#!/bin/bash
# Tests the logic: process recognition and a simulation of heavy workloads. Does not touch real processes.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
cc -std=gnu11 -Wall -Wextra -g -fsanitize=address,undefined -Isrc src/core.c src/agents.c tests/test_core.c -o build/test_core
./build/test_core
echo "All tests passed."
