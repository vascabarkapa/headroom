#!/bin/bash
# Testira logiku: prepoznavanje procesa i simulaciju velikih testova. Ne dira prave procese.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
cc -std=gnu11 -Wall -Wextra -g -fsanitize=address,undefined -Isrc src/core.c tests/test_core.c -o build/test_core
./build/test_core
echo "Svi testovi su prošli."
