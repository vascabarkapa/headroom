#pragma once
#include "core.h"
#include <signal.h>
Mem  mac_memory(void);
int  mac_list(Raw *out, int max);               // only this user's processes, sorted by pid
uint64_t mac_start(int pid, bool *stopped);     // 0 if the process does not exist
bool mac_slow(int pid, uint64_t start, bool on);
bool mac_signal(int pid, uint64_t start, int sig);
