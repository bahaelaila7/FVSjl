/* LD_PRELOAD for the strict oracles: FVS main's -ffpe-trap request becomes a no-op, so a run that the shipped build stops
   with SIGFPE continues with IEEE results (underflow -> 0/denormal, overflow -> Inf, 0/0 -> NaN). Same binary otherwise. */
void _gfortran_set_fpe(int excepts) { (void)excepts; }
