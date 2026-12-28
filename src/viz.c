/* xmb-viz: spectrum for the XMB. Same output as viz.py, without Python/numpy.
 * Captures the default sink monitor with parec and prints one line of 32 band levels (0-100) per frame. */
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/prctl.h>
#include <sys/wait.h>

#define RATE 48000
#define HOP 1600
#define WIN 2048
#define BANDS 32

static pid_t child = -1;

static void bye(int sig) {
    (void)sig;
    if (child > 0) kill(child, SIGTERM);
    _exit(0);
}

/* in-place iterative radix-2 FFT */
static void fft(double *re, double *im, int n) {
    for (int i = 1, j = 0; i < n; i++) {
        int bit = n >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) {
            double t = re[i]; re[i] = re[j]; re[j] = t;
            t = im[i]; im[i] = im[j]; im[j] = t;
        }
    }
    for (int len = 2; len <= n; len <<= 1) {
        double ang = -2.0 * M_PI / len;
        double wr = cos(ang), wi = sin(ang);
        for (int i = 0; i < n; i += len) {
            double cr = 1.0, ci = 0.0;
            for (int k = 0; k < len / 2; k++) {
                int a = i + k, b = i + k + len / 2;
                double xr = re[b] * cr - im[b] * ci, xi = re[b] * ci + im[b] * cr;
                re[b] = re[a] - xr; im[b] = im[a] - xi;
                re[a] += xr; im[a] += xi;
                double nr = cr * wr - ci * wi;
                ci = cr * wi + ci * wr; cr = nr;
            }
        }
    }
}

/* numpy.searchsorted(freqs, v) with the default side="left" on freqs[k] = k * RATE / WIN */
static int search(double v) {
    int k = 0, half = WIN / 2 + 1;
    while (k < half && (double)k * RATE / WIN < v) k++;
    return k;
}

int main(void) {
    int fd[2];
    if (pipe(fd) < 0) return 0;
    child = fork();
    if (child < 0) return 0;
    if (child == 0) {
        prctl(PR_SET_PDEATHSIG, SIGTERM);            /* parec dies with us */
        dup2(fd[1], 1);
        close(fd[0]); close(fd[1]);
        int null = open("/dev/null", O_WRONLY);
        if (null >= 0) dup2(null, 2);
        char rate[32];
        snprintf(rate, sizeof rate, "--rate=%d", RATE);
        execlp("parec", "parec", "-d", "@DEFAULT_MONITOR@", "--format=s16le", rate,
               "--channels=1", "--latency-msec=30", (char *)NULL);
        _exit(127);                                    /* no parec: nothing to show */
    }
    close(fd[1]);
    signal(SIGTERM, bye);
    signal(SIGINT, bye);

    int lo[BANDS], hi[BANDS];
    double tilt[BANDS], hann[WIN];
    for (int b = 0; b < BANDS; b++) {
        double f0 = 40.0 * pow(16000.0 / 40.0, (double)b / BANDS);
        double f1 = 40.0 * pow(16000.0 / 40.0, (double)(b + 1) / BANDS);
        lo[b] = search(f0);
        hi[b] = search(f1);
        if (hi[b] < lo[b] + 1) hi[b] = lo[b] + 1;
        tilt[b] = 14.0 * b / (BANDS - 1);               /* lift the highs: music energy falls off with frequency */
    }
    for (int i = 0; i < WIN; i++) hann[i] = 0.5 - 0.5 * cos(2.0 * M_PI * i / (WIN - 1));

    static double buf[WIN], re[WIN], im[WIN];
    short raw[HOP];
    double prev[BANDS] = {0}, peak = 0.3;               /* peak: running loudest level, for auto-gain */

    for (;;) {
        size_t got = 0;
        while (got < sizeof raw) {
            ssize_t n = read(fd[0], (char *)raw + got, sizeof raw - got);
            if (n <= 0) goto done;
            got += (size_t)n;
        }
        memmove(buf, buf + HOP, (WIN - HOP) * sizeof(double));
        for (int i = 0; i < HOP; i++) buf[WIN - HOP + i] = raw[i] / 32768.0;
        for (int i = 0; i < WIN; i++) { re[i] = buf[i] * hann[i]; im[i] = 0.0; }
        fft(re, im, WIN);

        double cur[BANDS], cmax = 0.0;
        for (int b = 0; b < BANDS; b++) {
            double lv = 0.0;
            for (int k = lo[b]; k < hi[b] && k <= WIN / 2; k++) {
                double m = sqrt(re[k] * re[k] + im[k] * im[k]) / (WIN / 4.0);
                if (m > lv) lv = m;
            }
            double db = 20.0 * log10(lv + 1e-9) + tilt[b];
            double c = (db + 54.0) / 54.0;
            cur[b] = c < 0 ? 0 : (c > 1 ? 1 : c);
            if (cur[b] > cmax) cmax = cur[b];
        }
        peak = fmax(fmax(cmax, peak * 0.997), 0.3);
        for (int b = 0; b < BANDS; b++) {
            double c = cur[b] * (0.92 / peak);
            c = c < 0 ? 0 : (c > 1 ? 1 : c);
            prev[b] = fmax(c, prev[b] * 0.80);          /* fast attack, smooth fall */
            printf(b ? " %d" : "%d", (int)(prev[b] * 100));
        }
        putchar('\n');
        fflush(stdout);
    }
done:
    if (child > 0) { kill(child, SIGTERM); waitpid(child, NULL, 0); }
    return 0;
}
