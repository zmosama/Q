#pragma once
#include <stdint.h>
#include <sys/types.h>

/// Temperatures in °C; a negative value means "no reading". Not thread-safe: call from one queue.
typedef struct { double cpu, cpu_max, gpu, ram, battery; } ns_temps_t;
ns_temps_t ns_read_temps(void);

typedef struct { char path[1024]; int64_t offset, size; int32_t read_only, fd; } ns_open_file_t;
/// Regular files a process has open, with each descriptor's read position. Returns the number written.
int ns_open_files(pid_t pid, ns_open_file_t *out, int max);

typedef struct { char name[16]; uint64_t rx, tx, baud, rx_packets, tx_packets; } ns_if_t;
/// Bytes in and out of every interface. The fields are 64 bits wide, but macOS rounds them and starts them over
/// every 4 GB for an app without Apple's own entitlement: the reader allows for that, with the packet counts, which
/// are exact and do not start over.
int ns_interfaces(ns_if_t *out, int max);

int ns_all_pids(pid_t *out, int max);
/// Executable path; 0 when unreadable.
int ns_pid_path(pid_t pid, char *out, int max);
/// Unix start time of a process; 0 when it is gone.
int64_t ns_pid_start(pid_t pid);
/// The process macOS holds responsible for this one (a WebKit helper's app), or the pid itself.
pid_t ns_responsible_pid(pid_t pid);
/// Activity Monitor's "Memory" for a process of this user; 0 when unreadable.
uint64_t ns_footprint(pid_t pid);
/// Both of the two below in one call.
void ns_usage(pid_t pid, uint64_t *footprint, uint64_t *disk);
/// Bytes a process of this user has read from and written to disks; 0 when unreadable.
uint64_t ns_disk_bytes(pid_t pid);
/// Runs a program on its own terminal and returns the master side, or -1. When the master closes, even because this app
/// was killed, the program gets SIGHUP: it can never outlive us.
int ns_spawn_on_terminal(const char *path, char *const argv[], pid_t *pid);
