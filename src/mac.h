#pragma once
#include "core.h"
#include <signal.h>
Mem  mac_memory(void);
int  mac_list(Raw *out, int max);               // samo procesi ovog korisnika, sortirani po pid-u; out čuva prošli spisak
uint64_t mac_start(int pid, bool *stopped);     // 0 ako proces ne postoji
bool mac_slow(int pid, uint64_t start, bool on);
bool mac_signal(int pid, uint64_t start, int sig);
