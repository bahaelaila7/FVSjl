# ORGANON INPFILE tree input (OC/OP): vorganon/orin.f option 4 (:400-330) → vorganon/org_intree.f ORG_INTREE.
#
# The ORIN block's INPFILE reads a file name from the next record and loads a prepared ORGANON .INP file: a stand header,
# three ACALIB records, a plot-type record and NTREES tree records. ORG_INTREE stores the trees the way INTREE does (point
# numbering by IPVEC, LNKCHN order, the DBH screen) with ORGANON's own fixed fields and none of INTREE's codes; orin.f then
# sets BAF=-1, BRK=0 (every tree on a 1-acre "fixed" plot: PROB = EXPF/IPTINV), LNOTRE and LORGPREP (CRATET skips the ORGANON
# PREPARE — the file is already prepared).

const _ORG_HDR = (title = FormatField(1, 20, :string, 0), onpts = FormatField(21, 24, :int, 0),
                  ntrees = FormatField(25, 28, :int, 0), site1 = FormatField(29, 33, :float, 1),
                  site2 = FormatField(34, 38, :float, 1), even = FormatField(39, 39, :string, 0),
                  rad = FormatField(40, 40, :string, 0), ostage = FormatField(41, 43, :int, 0),
                  over = FormatField(60, 60, :int, 0), msdi1 = FormatField(81, 85, :float, 0),
                  msdi2 = FormatField(86, 90, :float, 0), msdi3 = FormatField(91, 95, :float, 0))
# FORMAT(I3,2I2,2F5.1,F4.2,F8.4,F5.2,I3,T1,A3): OSPP, OSPGP, OUSER, ODBH, OHT, OCR, OEXPF, ODGRO, OPOINT, CSPI
const _ORG_TREE = (odbh = FormatField(8, 12, :float, 1),
                   oht = FormatField(13, 17, :float, 1), ocr = FormatField(18, 21, :float, 2),
                   oexpf = FormatField(22, 29, :float, 4), odgro = FormatField(30, 34, :float, 2),
                   opoint = FormatField(35, 37, :int, 0))

"""
    org_intree!(s, path) -> Bool

INPFILE (orin.f:400-318) + ORG_INTREE (org_intree.f). `false` when the file does not open (orin.f:420: only an echo line,
no error). Header (FORMAT A20,2I4,2F5.1,2A1,2I3,3I4,3I1,19X,3F5.0,F6.0): SITE1/SITE2 → SITEAR (OC DF 7 / PP 18, OP DF 16 /
WH 19 — unconditionally), MSDI 1-3 → SDIDEF when > 0 (OC 7/18/4, OP 16/15/2+3), EVEN/RAD 'F' ⇒ INDS(4)/INDS(3) = 0, STAGE → IAGE,
OVER → IMODTY, NPTS → IPTINV when > 0; 3×19F5.2 OCALIB → ACALIB(1:3,1:18) where ≠ 1. Each tree: IDTREE = its slot, PROB =
EXPF, DBH, HT, DG = DGRO, HTG = 0, ICR = NINT(CR·100) (no INTREE crown-code conversion), ABIRTH 0, no damage codes (ISPECL =
OUSER is then zeroed by DAMCDS → BASDAM, basdam.f:39 — MEASURED FVSoc_up FVS_TreeList SSCD 0 for user codes 3/7), species
from CSPI = cols 1-3 (a leading blank read as '0'), DBH < 0.0001 or ≥ 999 screened out.
"""
function org_intree!(s::StandState, path::AbstractString)::Bool
    isfile(path) || return false
    v = s.variant; p = s.plot; c = s.control
    lines = readlines(path)
    hdr = rpad(lines[1], 101)
    site1 = _field_float(hdr, _ORG_HDR.site1); site2 = _field_float(hdr, _ORG_HDR.site2)
    msdi = (_field_float(hdr, _ORG_HDR.msdi1), _field_float(hdr, _ORG_HDR.msdi2), _field_float(hdr, _ORG_HDR.msdi3))
    if v isa OregonCoast
        p.sp_site_index[7] = site1; p.sp_site_index[18] = site2
        msdi[1] > 0f0 && (p.sp_sdi_def[7] = msdi[1])
        msdi[2] > 0f0 && (p.sp_sdi_def[18] = msdi[2])
        msdi[3] > 0f0 && (p.sp_sdi_def[4] = msdi[3])
    else
        p.sp_site_index[16] = site1; p.sp_site_index[19] = site2
        msdi[1] > 0f0 && (p.sp_sdi_def[16] = msdi[1])
        msdi[2] > 0f0 && (p.sp_sdi_def[15] = msdi[2])
        msdi[3] > 0f0 && (p.sp_sdi_def[2] = msdi[3]; p.sp_sdi_def[3] = msdi[3])
    end
    hdr[39] == 'F' && (c.org_inds[4] = Int32(0))
    hdr[40] == 'F' && (c.org_inds[3] = Int32(0))
    ostage = _field_int(hdr, _ORG_HDR.ostage); ostage > 0 && (p.stand_age = ostage)
    # org_intree.f:136, unchecked. OP: SITSET keeps 2/3 and makes anything else 2 (op/sitset.f:58-70 → VERSION). OC: VERSION
    # stays 1 = SWO (oc/grinit.f:345), IMODTY reaches only the ORGVOLS volumes (organon/vols.f:223).
    over = _field_int(hdr, _ORG_HDR.over)
    over > 0 && (c.org_imodty = over)
    onpts = _field_int(hdr, _ORG_HDR.onpts)
    onpts > 0 && (p.points_inv = onpts; c.iptinv_set = true)
    for i in 1:3
        r = rpad(lines[1+i], 95)
        for ii in 1:18
            x = _field_float(r, FormatField(5ii - 4, 5ii, :float, 2))
            x != 1f0 && (s.calib.organon_acalib[i, ii] = x)
        end
    end
    ntrees = _field_int(hdr, _ORG_HDR.ntrees)
    recs = TreeRecord[]; ocr = Int32[]; tr = dbg_any(s) ? Tuple[] : nothing      # tr: the raw fields for ORG_INTREE's DEBUG line
    k = 0; rows = Int[]; nrow = 0                                         # the record numbers IRECRD of the trees kept, then of all
    for l in lines[6:min(end, 5 + ntrees)]
        nrow += 1
        r = rpad(l, 101)
        d = _field_float(r, _ORG_TREE.odbh)
        tr === nothing || push!(tr, (" OSPP=", _field_int(r, FormatField(1, 3, :int, 0)), " OSPGP=", _field_int(r, FormatField(4, 5, :int, 0)), " OUSER=",
            _field_int(r, FormatField(6, 7, :int, 0)), " ODBH=", d, " OHT=", _field_float(r, _ORG_TREE.oht), " OCR=", _field_float(r, _ORG_TREE.ocr),
            " OEXPF=", _field_float(r, _ORG_TREE.oexpf), " ODGRO=", _field_float(r, _ORG_TREE.odgro), " OPOINT=", _field_int(r, _ORG_TREE.opoint)))
        (d < 0.0001f0 || d >= 999f0) && continue                         # LDELTR (org_intree.f:291-298, SDLO 0 / SDHI 999)
        k += 1; push!(rows, nrow)
        cspi = r[1:3]; cspi[1] == ' ' && (cspi = "0" * cspi[2:3])
        icr = round(Int32, _field_float(r, _ORG_TREE.ocr) * 100f0, RoundNearestTiesAway)
        push!(recs, TreeRecord(_field_int(r, _ORG_TREE.opoint), Int32(k), _field_float(r, _ORG_TREE.oexpf), Int32(1),
                               rpad(strip(cspi), 8), d, _field_float(r, _ORG_TREE.odgro), _field_float(r, _ORG_TREE.oht), 0f0,
                               0f0, icr, ntuple(_ -> Int32(0), 6), Int32(0), Int32(0), ntuple(_ -> Int32(0), 5), 0f0))
        push!(ocr, icr)
    end
    t = s.trees; n0 = t.n
    lo, hi, sp = c.scrn_lo, c.scrn_hi, c.scrn_sp
    c.scrn_lo = 0f0; c.scrn_hi = 999f0; c.scrn_sp = 0                    # ORG_INTREE's own screen (SDLO/SDHI/ISDSP locals)
    tr === nothing || (dbg_saved(s)[:org_intree] = tr)
    ingest_tree_records!(s, recs; org = true, rows = push!(rows, nrow))
    c.scrn_lo, c.scrn_hi, c.scrn_sp = lo, hi, sp
    @inbounds for j in 1:(t.n - n0)
        i = n0 + j
        t.crown_pct[i] = ocr[j]; t.crown_ratio[i] = Float32(ocr[j])     # ICR = NINT(OCR·100) as read
    end
    p.baf = -1f0; p.min_dbh_var_plot = 0f0                              # orin.f:308-309 BAF=-1, BRK=0
    c.lorgprep = true                                                   # orin.f:315 (and LNOTRE, :310)
    return true
end
