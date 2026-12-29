/* fvsjl_call.c - the bridge between the libraries FVS<v>.so and Julia, which runs FVSjl.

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
static char failure[4400];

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
    snprintf(path, sizeof path, "%s/libjulia.so", dir);
    void *h = dlopen(path, RTLD_NOW | RTLD_LOCAL | RTLD_NODELETE);
    if (!h) { snprintf(failure, sizeof failure, "%s", dlerror()); return NULL; }
    void (*parse)(int *, char ***) = (void (*)(int *, char ***))dlsym(h, "jl_parse_opts");
    void (*init)(const char *, const char *) = (void (*)(const char *, const char *))dlsym(h, "jl_init_with_image_file");
    void *(*eval)(const char *) = (void *(*)(const char *))dlsym(h, "jl_eval_string");
    void *(*address)(void *) = (void *(*)(void *))dlsym(h, "jl_unbox_voidpointer");
    if (!parse || !init || !eval || !address) { snprintf(failure, sizeof failure, "%s is not the Julia that build.jl puts here", path); return NULL; }
    /* Julia, its packages and FVSjl come from this directory only, whatever the caller's environment says. */
    static const char *names[] = {"JULIA_DEPOT_PATH", "JULIA_LOAD_PATH", "JULIA_PROJECT"};
    char *old[3], sys[4200];
    for (int i = 0; i < 3; i++) keep_env(names[i], &old[i]);
    snprintf(sys, sizeof sys, "%s/julia/sys.so", dir);
    *strrchr(dir, '/') = 0; /* <root> */
    snprintf(path, sizeof path, "%s/share/julia", dir); setenv(names[0], path, 1);
    snprintf(path, sizeof path, "%s/share/julia/FVSjl:@stdlib", dir); setenv(names[1], path, 1);
    unsetenv(names[2]);
    static char *words[] = {"fvsjl", "--handle-signals=no", "--threads=1,0", "--gcthreads=1", "--startup-file=no", "-g0", NULL}; /* -g0 as in build.jl */
    char **argv = words;
    int argc = 6;
    parse(&argc, &argv);
    snprintf(path, sizeof path, "%s/bin", dir);
    init(path, sys);
    /* Two steps: what the first one loads can be named from the second one on. */
    void *p = eval("try import FVSjl; true catch e; Base.display_error(stderr, e, catch_backtrace()) end") ?
              eval("isdefined(Main, :FVSjl) ? (FVSjl.set_root!(joinpath(Sys.BINDIR, \"..\", \"share\", \"julia\", \"FVSjl\")); FVSjl.library_pointer()) : C_NULL") : NULL;
    for (int i = 0; i < 3; i++) restore_env(names[i], old[i]);
    call_fn call = p ? (call_fn)address(p) : NULL;
    if (!call) snprintf(failure, sizeof failure, "FVSjl in %s could not be loaded", dir);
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
