/* fvsjl_call.c - the bridge between the libraries FVS<v>.so and libfvsjl.so, which holds FVSjl and the Julia runtime.

   One thread of its own runs all Julia code: Julia needs a stack it knows and can only be started once in a process, and the
   callers (R, Python) may call from any thread. A call hands over the routine's number and the addresses of its arguments and
   waits. Calls from several threads are taken one after the other. Julia starts at the first call, without signal handlers
   and with one thread, so that SIGINT and the others stay with the caller. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define STACK_SIZE (256UL * 1024 * 1024) /* address space, not memory: only the pages that are used count */

typedef void (*call_fn)(const char *, int, void **);

static pthread_mutex_t caller = PTHREAD_MUTEX_INITIALIZER; /* held by the one call that is running */
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t change = PTHREAD_COND_INITIALIZER;
static enum { IDLE, READY, DONE } state = IDLE;
static struct { const char *variant; int k; void **args; } job;
static pid_t owner = 0; /* the process whose thread runs Julia */
static char failure[1024];

static void keep_env(const char *name, char **old) {
    const char *v = getenv(name);
    *old = v ? strdup(v) : NULL;
}
static void restore_env(const char *name, char *old) {
    if (old) { setenv(name, old, 1); free(old); } else unsetenv(name);
}

static call_fn start_julia(void) {
    Dl_info me;
    char dir[4096], path[4200];
    if (!dladdr((void *)&start_julia, &me) || !realpath(me.dli_fname, dir)) {
        snprintf(failure, sizeof failure, "cannot find its own directory");
        return NULL;
    }
    *strrchr(dir, '/') = 0; /* <root>/lib */
    if (dlsym(RTLD_DEFAULT, "jl_is_initialized")) {
        snprintf(failure, sizeof failure, "this process already runs Julia; there can be only one");
        return NULL;
    }
    snprintf(path, sizeof path, "%s/libfvsjl.so", dir);
    void *h = dlopen(path, RTLD_NOW | RTLD_LOCAL | RTLD_NODELETE);
    if (!h) { snprintf(failure, sizeof failure, "%s", dlerror()); return NULL; }
    void (*init)(int, char **) = (void (*)(int, char **))dlsym(h, "init_julia");
    void (*root)(const char *) = (void (*)(const char *))dlsym(h, "fvsjl_set_root");
    call_fn call = (call_fn)dlsym(h, "fvsjl_library_call");
    if (!init || !root || !call) { snprintf(failure, sizeof failure, "%s is not the library of FVSjl", path); return NULL; }
    char *depot, *load;
    keep_env("JULIA_DEPOT_PATH", &depot); keep_env("JULIA_LOAD_PATH", &load);
    static char *argv[] = {"fvsjl", "--handle-signals=no", "--threads=1,0", "--gcthreads=1", "--startup-file=no", NULL};
    init(5, argv);
    restore_env("JULIA_DEPOT_PATH", depot); restore_env("JULIA_LOAD_PATH", load);
    *strrchr(dir, '/') = 0; /* <root> */
    root(dir);
    return call;
}

static void *julia_thread(void *unused) {
    (void)unused;
    call_fn call = start_julia();
    pthread_mutex_lock(&lock);
    for (;;) {
        while (state != READY) pthread_cond_wait(&change, &lock);
        pthread_mutex_unlock(&lock);
        if (call) call(job.variant, job.k, job.args);
        pthread_mutex_lock(&lock);
        state = DONE;
        pthread_cond_broadcast(&change);
    }
    return NULL;
}

static int start_thread(void) {
    pthread_attr_t a;
    pthread_t t;
    sigset_t all, old;
    /* Signals of the process go to the caller's threads; those a fault raises cannot be put off. */
    sigfillset(&all);
    sigdelset(&all, SIGSEGV); sigdelset(&all, SIGBUS); sigdelset(&all, SIGFPE); sigdelset(&all, SIGILL); sigdelset(&all, SIGTRAP);
    sigdelset(&all, SIGABRT);
    pthread_attr_init(&a);
    pthread_attr_setstacksize(&a, STACK_SIZE);
    pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
    pthread_sigmask(SIG_SETMASK, &all, &old);
    int rc = pthread_create(&t, &a, julia_thread, NULL);
    pthread_sigmask(SIG_SETMASK, &old, NULL);
    pthread_attr_destroy(&a);
    return rc;
}

__attribute__((visibility("default"))) void fvsjl_call(const char *variant, int k, void **args) {
    if (owner != 0 && owner != getpid()) { /* a child of fork(): the thread did not come along */
        static const char m[] = "FVSjl: the library was used before fork() and cannot be used in the child process\n";
        if (write(2, m, sizeof m - 1) < 0) {}
        abort();
    }
    pthread_mutex_lock(&caller);
    if (owner == 0) {
        int rc = start_thread();
        if (rc) { fprintf(stderr, "FVSjl: cannot start a thread: %s\n", strerror(rc)); abort(); }
        owner = getpid();
    }
    pthread_mutex_lock(&lock);
    job.variant = variant; job.k = k; job.args = args;
    state = READY;
    pthread_cond_broadcast(&change);
    while (state != DONE) pthread_cond_wait(&change, &lock);
    state = IDLE;
    pthread_mutex_unlock(&lock);
    if (failure[0]) { fprintf(stderr, "FVSjl: %s\n", failure); abort(); }
    pthread_mutex_unlock(&caller);
}
