/* neighbours.c: the stands of the variants that have none of their own (KT, BC, OC, OP, ON), chosen from those of their neighbours. Called by neighbours.py; the distance is that of select.jl.
   1. cover: of each group of stands in the input (one forest, one habitat, one damage code, ...) at least two
   2. far: always the stand farthest from all that the variant has already
   In both, a stand that no other variant has goes before one that another variant has. Several variants with a common pool take turns. */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
enum { K = 13, C = 8, S = 24 };
static int N, V, G, *Z, *users, *need, *count; static float wn[K], wc[C], *X, *M, *near; static unsigned char *pool, *own;
static void rd(void *p, size_t n, FILE *f) { if (fread(p, 1, n, f) != n) { fprintf(stderr, "input too short\n"); exit(1); } }
static void add(int v, int p) {
    float W = 2, *nr = near + (size_t)v * N; for (int k = 0; k < K; k++) W += wn[k]; for (int c = 0; c < C; c++) W += wc[c];
    own[(size_t)v * N + p] = 1; users[p]++; count[v]++;
    for (int i = 0; i < N; i++) {
        float d = 0, s = 0; const float *a = X + (size_t)i * K, *b = X + (size_t)p * K, *m = M + (size_t)i * S, *q = M + (size_t)p * S; const int *y = Z + (size_t)i * C, *z = Z + (size_t)p * C;
        for (int k = 0; k < K; k++) { float e = fabsf(a[k] - b[k]); d += wn[k] * (isnan(e) ? (isnan(a[k]) && isnan(b[k]) ? 0.f : 1.f) : e); }
        for (int c = 0; c < C; c++) d += y[c] == z[c] ? 0.f : wc[c];
        for (int k = 0; k < S; k++) s += fabsf(m[k] - q[k]);
        d = (d + s) / W; if (d < nr[i]) nr[i] = d;                                    /* the mixture of species has the weight 2, and half the sum of the differences is its distance */
    }
}
/* of these n stands (l = 0: of all) the one with the fewest other users, among these the farthest */
static int pick(int v, const int *l, int n) {
    int p = -1; const float *nr = near + (size_t)v * N; const unsigned char *o = own + (size_t)v * N, *in = pool + (size_t)v * N;
    for (int k = 0; k < n; k++) { int i = l ? l[k] : k; if (in[i] && !o[i] && (p < 0 || users[i] < users[p] || (users[i] == users[p] && nr[i] > nr[p]))) p = i; }
    return p;
}
static void take(int v, int p, int c) { float d = near[(size_t)v * N + p]; printf("%d %d %d %d %.4f\n", v, p, c, users[p], d > 1 ? 1. : d); add(v, p); }
int main(int n, char **a) {
    FILE *f = fopen(a[n - 1], "rb"); int h[2]; if (!f) return 1;
    rd(h, sizeof h, f); N = h[0]; V = h[1]; rd(wn, sizeof wn, f); rd(wc, sizeof wc, f);
    size_t z = N; X = malloc(z * K * 4); Z = malloc(z * C * 4); M = malloc(z * S * 4); users = malloc(z * 4); pool = malloc(z * V); own = calloc(z, V); near = malloc(z * V * 4); need = malloc(4 * V); count = calloc(V, 4);
    rd(X, z * K * 4, f); rd(Z, z * C * 4, f); rd(M, z * S * 4, f); rd(users, z * 4, f); rd(pool, z * V, f); rd(need, 4 * V, f); for (size_t i = 0; i < z * V; i++) near[i] = INFINITY;
    for (int v = 0; v < V; v++) { int g, p; rd(&g, 4, f); while (g--) { rd(&p, 4, f); add(v, p); users[p]--; } count[v] = 0; }       /* what it has from earlier steps; already in users */
    rd(&G, 4, f); int **l = malloc(sizeof(int *) * G), *m = malloc(4 * G); for (int g = 0; g < G; g++) { rd(m + g, 4, f); l[g] = malloc(4 * m[g]); rd(l[g], 4 * m[g], f); }
    for (int v = 0; v < V; v++) for (int g = 0; g < G; g++) {
        int has = 0, p; for (int k = 0; k < m[g]; k++) has += own[(size_t)v * N + l[g][k]];
        while (has < 2 && count[v] < need[v] && (p = pick(v, l[g], m[g])) >= 0) { take(v, p, g); has++; }
    }
    for (int more = 1; more;) { more = 0; for (int v = 0; v < V; v++) { int p = count[v] < need[v] ? pick(v, 0, N) : -1; if (p >= 0) { take(v, p, -1); more = 1; } } }
    return 0;
}
