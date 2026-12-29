#include "CSensors.h"
#include <IOKit/IOKitLib.h>
#include <fcntl.h>
#include <libproc.h>
#include <net/if.h>
#include <net/if_dl.h>
#include <net/route.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include <util.h>

// ── SMC ──────────────────────────────────────────────────────────────────────
typedef struct {
    uint32_t key;
    struct { uint8_t major, minor, build, reserved; uint16_t release; } vers;
    struct { uint16_t version, length; uint32_t cpu, gpu, mem; } limits;
    struct { uint32_t size, type; uint8_t attr; } info;
    uint8_t result, status, data8;
    uint32_t data32;
    uint8_t bytes[32];
} smc_t;

enum { SMC_READ = 5, SMC_INDEX = 8, SMC_INFO = 9, MAX_KEYS = 256 };

static io_connect_t conn;
static uint32_t cpu_keys[MAX_KEYS], gpu_keys[MAX_KEYS], battery_keys[8];
static int cpu_n, gpu_n, battery_n, has_ram, scanned;

static int smc(smc_t *in, smc_t *out) {
    size_t n = sizeof *out;
    return IOConnectCallStructMethod(conn, 2, in, sizeof *in, out, &n) == KERN_SUCCESS && out->result == 0;
}

static int is_float(uint32_t key) {
    smc_t q = {.key = key, .data8 = SMC_INFO}, a = {0};
    return smc(&q, &a) && a.info.type == 'flt ';
}

/// The value of a key known to be a float, or -1.
static float read_key(uint32_t key) {
    smc_t r = {.key = key, .data8 = SMC_READ}, v = {0};
    r.info.size = 4;
    if (!smc(&r, &v)) return -1;
    float f;
    memcpy(&f, v.bytes, 4);
    return f;
}

static void scan(void) {
    scanned = 1;
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!s) return;
    kern_return_t kr = IOServiceOpen(s, mach_task_self(), 0, &conn);
    IOObjectRelease(s);
    if (kr != KERN_SUCCESS) { conn = 0; return; }
    smc_t q = {.key = '#KEY', .data8 = SMC_READ}, a = {0};
    q.info.size = 4;
    if (!smc(&q, &a)) return;
    uint32_t n = (uint32_t)a.bytes[0] << 24 | a.bytes[1] << 16 | a.bytes[2] << 8 | a.bytes[3];
    for (uint32_t i = 0; i < n; i++) {
        smc_t iq = {.data8 = SMC_INDEX, .data32 = i}, ia = {0};
        if (!smc(&iq, &ia)) continue;
        // Measured on this M3 Max: Tp** follow CPU load, Tg** follow GPU load.
        uint32_t family = ia.key >> 16;
        if (family == ('T' << 8 | 'p') && cpu_n < MAX_KEYS && is_float(ia.key)) cpu_keys[cpu_n++] = ia.key;
        if (family == ('T' << 8 | 'g') && gpu_n < MAX_KEYS && is_float(ia.key)) gpu_keys[gpu_n++] = ia.key;
        // TB0T, TB1T…: the battery's cells
        if (family == ('T' << 8 | 'B') && (ia.key & 0xff) == 'T' && battery_n < 8 && is_float(ia.key)) battery_keys[battery_n++] = ia.key;
    }
    has_ram = is_float('TRDX');
}

static double mean(const uint32_t *keys, int n, double *max) {
    double sum = 0, top = -1;
    int used = 0;
    for (int i = 0; i < n; i++) {
        float f = read_key(keys[i]);
        // a parked core cluster answers exactly 40.0 — a placeholder, not a temperature
        if (f < 10 || f > 125 || f == 40.0f) continue;
        sum += f; used++;
        if (f > top) top = f;
    }
    if (max) *max = top;
    return used ? sum / used : -1;
}

ns_temps_t ns_read_temps(void) {
    ns_temps_t t = {-1, -1, -1, -1, -1};
    if (!scanned) scan();
    if (!conn) return t;
    t.cpu = mean(cpu_keys, cpu_n, &t.cpu_max);
    t.gpu = mean(gpu_keys, gpu_n, NULL);
    float ram = has_ram ? read_key('TRDX') : -1;   // the highest of the 16 memory-channel sensors TRD0…TRDf
    if (ram > 10 && ram < 125) t.ram = ram;
    for (int i = 0; i < battery_n; i++) {
        float f = read_key(battery_keys[i]);
        if (f > 1 && f < 90 && f > t.battery) t.battery = f;
    }
    return t;
}

// ── Processes ────────────────────────────────────────────────────────────────
int ns_open_files(pid_t pid, ns_open_file_t *out, int max) {
    int bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, NULL, 0);
    if (bytes <= 0) return 0;
    struct proc_fdinfo *fds = malloc(bytes);
    if (!fds) return 0;
    bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, fds, bytes);
    int n = 0;
    for (int i = 0; i < bytes / (int)sizeof *fds && n < max; i++) {
        if (fds[i].proc_fdtype != PROX_FDTYPE_VNODE) continue;
        struct vnode_fdinfowithpath v;
        if (proc_pidfdinfo(pid, fds[i].proc_fd, PROC_PIDFDVNODEPATHINFO, &v, sizeof v) < (int)sizeof v) continue;
        if (!S_ISREG(v.pvip.vip_vi.vi_stat.vst_mode)) continue;
        strlcpy(out[n].path, v.pvip.vip_path, sizeof out[n].path);
        out[n].offset = v.pfi.fi_offset;
        out[n].size = v.pvip.vip_vi.vi_stat.vst_size;
        out[n].read_only = (v.pfi.fi_openflags & 3) == 1;   // FREAD without FWRITE
        out[n].fd = fds[i].proc_fd;
        n++;
    }
    free(fds);
    return n;
}

int ns_all_pids(pid_t *out, int max) { return proc_listallpids(out, max * (int)sizeof(pid_t)); }
int ns_pid_path(pid_t pid, char *out, int max) { return proc_pidpath(pid, out, max) > 0; }

int64_t ns_pid_start(pid_t pid) {
    struct proc_bsdinfo b;
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &b, sizeof b) < (int)sizeof b) return 0;
    return (int64_t)b.pbi_start_tvsec;
}

// ── Network ──────────────────────────────────────────────────────────────────
int ns_interfaces(ns_if_t *out, int max) {
    int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    size_t len = 0;
    if (sysctl(mib, 6, NULL, &len, NULL, 0) < 0) return 0;
    len += 4096;
    char *buf = malloc(len);
    if (!buf || sysctl(mib, 6, buf, &len, NULL, 0) < 0) { free(buf); return 0; }
    int n = 0;
    for (char *p = buf; p < buf + len && n < max;) {
        struct if_msghdr *h = (struct if_msghdr *)p;
        if (h->ifm_msglen == 0) break;
        if (h->ifm_type == RTM_IFINFO2) {
            struct if_msghdr2 *m = (struct if_msghdr2 *)p;
            // the name follows the header: asking the system for it would list every interface again
            struct sockaddr_dl *d = (struct sockaddr_dl *)(m + 1);
            if ((char *)d + sizeof *d <= p + h->ifm_msglen && d->sdl_family == AF_LINK && d->sdl_nlen > 0 && d->sdl_nlen < IF_NAMESIZE) {
                memcpy(out[n].name, d->sdl_data, d->sdl_nlen);
                out[n].name[d->sdl_nlen] = 0;
                out[n].rx = m->ifm_data.ifi_ibytes;
                out[n].tx = m->ifm_data.ifi_obytes;
                out[n].baud = m->ifm_data.ifi_baudrate;
                out[n].rx_packets = m->ifm_data.ifi_ipackets;
                out[n].tx_packets = m->ifm_data.ifi_opackets;
                n++;
            }
        }
        p += h->ifm_msglen;
    }
    free(buf);
    return n;
}

extern pid_t responsibility_get_pid_responsible_for_pid(pid_t) __attribute__((weak_import));
pid_t ns_responsible_pid(pid_t pid) {
    if (!responsibility_get_pid_responsible_for_pid) return pid;
    pid_t r = responsibility_get_pid_responsible_for_pid(pid);
    return r > 0 ? r : pid;
}

uint64_t ns_footprint(pid_t pid) {
    struct rusage_info_v4 r;
    return proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&r) == 0 ? r.ri_phys_footprint : 0;
}

int ns_spawn_on_terminal(const char *path, char *const argv[], pid_t *pid) {
    int master = -1, top = getdtablesize();
    pid_t p = forkpty(&master, NULL, NULL, NULL);
    if (p < 0) return -1;
    if (p == 0) {
        // nothing of the app's goes with it: an inherited pipe would keep another helper waiting for its end
        for (int fd = 3; fd < top; fd++) close(fd);
        execv(path, argv);
        _exit(127);
    }
    fcntl(master, F_SETFD, FD_CLOEXEC);
    *pid = p;
    return master;
}

void ns_usage(pid_t pid, uint64_t *footprint, uint64_t *disk) {
    struct rusage_info_v4 r;
    int ok = proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&r) == 0;
    *footprint = ok ? r.ri_phys_footprint : 0;
    *disk = ok ? r.ri_diskio_bytesread + r.ri_diskio_byteswritten : 0;
}

uint64_t ns_disk_bytes(pid_t pid) {
    struct rusage_info_v4 r;
    return proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&r) == 0 ? r.ri_diskio_bytesread + r.ri_diskio_byteswritten : 0;
}
