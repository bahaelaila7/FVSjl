// Runs the patched CFIM driver (docs/patches/livecrash_cfim.patch) on the inputs of kernel.in and writes kernel.save: flag, intensity (W/m), spread (m/s), flame height (m), particle temperature (K, 0 when not heated, ignited or NaN), path length.
// Build next to the patched fire/cfim sources and run (from their directory, with this file copied there):
//   g++-16 -w -DANSI -DCMPgcc -Dunix kernel_harness.cpp nrutilcpp.cpp ran2.cpp rebin.cpp rk4.cpp rkdumb.cpp vegas.cpp -o h && ./h < kernel.in > kernel.save
// A line of kernel.in: CFIM_INPUT(1:25), the 1-hr fuel load (tons/ac) and the path length the static x2 starts from.
#include <stdio.h>
#include "cfim.cpp"
int main()
{
    double v[27]; float a[26], f[13] = {0}, o[10];
    for (;;)
    {
        for (int i = 0; i < 27; i++) if (scanf("%lf", &v[i]) != 1) return 0;
        for (int i = 0; i < 25; i++) a[i] = (float)v[i];
        f[0] = (float)v[25]; f[1] = 1.f; f[2] = .5f; f[4] = .5f; f[5] = 2000.f; f[6] = 1800.f; f[7] = 1500.f;
        f[8] = f[9] = f[10] = 8000.f; f[11] = 1.f; f[12] = .25f;
        x2 = v[26]; Tp = 0;
        cfim_driver_(a, o, f);
        printf("%d %a %a %a %a %a\n", (int)o[1], iByram, ROS, flameheight, (int)o[1] || !(flamedepth > 0.) || Tp != Tp ? 0. : Tp, x2);
    }
}
