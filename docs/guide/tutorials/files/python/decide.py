# Steps through a run and thins when the stand gets too full.
import sys
from fvs import FVS

fvs = FVS(sys.argv[1])                       # for example lib/FVSie.so
fvs.start("--keywordfile=grow.key")
fvs.stop_at(2, -1)                           # stop in every cycle, when the values of the stand are known

while fvs.run():
    if fvs.at_end_of_stand():
        continue
    year, ba = int(fvs.value("year")), fvs.value("bba")
    print(f"{year}: basal area {ba:.0f}, thickest tree {max(fvs.trees('dbh')):.1f} inches")
    if ba > 150:
        fvs.add_activity(year, 225, [100, 1, 0, 999, 0, 999])       # 225 is THINBBA: from below to 100
        print("      thinned to 100")
