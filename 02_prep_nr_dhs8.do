*==============================================================*
* 02_prep_nr_dhs8.do  -  one DHS-8 NR file -> analytic file
*   called from master as:  do 02_prep_nr_dhs8.do CC "path/CCNR8xFL.dta"
*   Generalized from the Ethiopia DHS-8 code. Country-specific codes
*   (m15, m72/m76, m3d-m3j) are classified from value/variable LABELS
*   and printed to the log -> REVIEW EACH COUNTRY'S LOG.
*==============================================================*
args cc file
display as result _n "==================== `cc' ====================" _n "`file'"

use "`file'", clear

* variable list per country (for checking codes)
preserve
describe, replace clear
keep name varlab vallab type
capture mkdir "$data/Varnames"
export delimited using "$data/Varnames/`cc'8_dhs_variables.txt", delimiter(tab) replace
restore

*==============================================================*
* 0. Required variables: create as missing if absent, warn if empty
*==============================================================*
local need pidx midx pord p0 p3 p5 p6 p18 p32 v005 v008 v008a v011 v021 v022 ///
           m1 m1a m1d m4 m13 m14 m15 m17 m19 m19a m34 m42c m42d m42e m45 ///
           m70 m71 m72 m74 m75 m76 m77 m77a m3a m3b m3c m3g m3k m3n
local absent ""
local empty  ""
foreach v of local need {
    capture confirm variable `v'
    if _rc {
        quietly gen byte `v' = .
        local absent `absent' `v'
    }
    else {
        quietly count if !missing(`v')
        if r(N) == 0 local empty `empty' `v'
    }
}
if "`absent'" != "" display as error "`cc': NOT IN FILE (created as missing): `absent'"
if "`empty'"  != "" display as error "`cc': in file but EMPTY (not asked?): `empty'"

isid caseid pidx

*==============================================================*
* 00. Pregnancy-related risk factors
*==============================================================*
gen age_preg = int((p3 - v011)/12)
gen byte rf_age = (age_preg < 20 | age_preg > 35) if !missing(age_preg)
label variable rf_age "Age <20 or >35 at index pregnancy"

gen byte cs = (m17 == 1) if !missing(m15)
label variable cs "C-section at this pregnancy"

sort caseid p3 pidx
by caseid: gen _cs_cum = sum(cs == 1)
gen byte prev_cs = (_cs_cum - (cs == 1)) > 0
label variable prev_cs "Previous C-section (unknown/no earlier pregnancy = No)"
drop _cs_cum

bysort caseid (p3 pidx): gen preg_rank = _N - _n + 1     // 1 = most recent pregnancy

*==============================================================*
* 1. ANALYTIC SAMPLE: most recent live birth, including twins
*==============================================================*
drop if missing(midx) | midx == 0
keep if p32 == 1
gen byte twin = (p0 > 0) if !missing(p0)
label variable twin "Multiple birth (twin/triplet)"

bysort caseid: egen _lastbirth = max(p18)
keep if p18 == _lastbirth
drop _lastbirth

bysort caseid: gen _n_child = _N
assert twin == 1 if _n_child > 1
drop _n_child

*==============================================================*
* 2. Twins: copy pregnancy-level answers to the co-twin
*==============================================================*
local preglevel m1 m1a m1d m13 m14 m42a m42c m42d m42e m42m m45 m15 m17 ///
                m2a m2b m2c m2d m2e m2f m2g m2h m2i m2j m2k m2n ///
                m3a m3b m3c m3d m3e m3f m3g m3h m3i m3j m3k m3n
local fill ""
foreach v of local preglevel {
    capture confirm numeric variable `v'
    if !_rc local fill `fill' `v'
}
foreach v of local fill {
    bysort caseid p18 (`v'): gen _fill = `v'[1]
    quietly replace `v' = _fill if missing(`v') & twin == 1
    drop _fill
}

*==============================================================*
* 3. Outcome: neonatal death
*==============================================================*
clonevar alive = p5
gen byte ndeath28 = .
replace ndeath28 = 1 if alive == 0 & inrange(p6, 100, 127)
replace ndeath28 = 0 if alive == 0 & inrange(p6, 128, 130)
replace ndeath28 = 0 if alive == 0 & inrange(p6, 201, 297)
replace ndeath28 = 0 if alive == 0 & inrange(p6, 301, 397)
replace ndeath28 = 1 if alive == 0 & inlist(p6, 198, 199, 200)
replace ndeath28 = 0 if alive == 1
label variable ndeath28 "Neonatal death (0-27 days)"

gen byte day0_death = (alive == 0 & p6 == 100)
label variable day0_death "Died on day of birth"

gen byte ndeath_d1_27 = ndeath28
replace ndeath_d1_27 = . if day0_death == 1
label variable ndeath_d1_27 "Neonatal death day 1-27 (MAIN; day-0 deaths excluded)"

gen byte ndeath_d2_27 = ndeath28
replace ndeath_d2_27 = . if alive == 0 & inlist(p6, 100, 101)
label variable ndeath_d2_27 "Neonatal death day 2-27 (sens.)"

gen age_days = v008a - p18
label variable age_days "Child's age at interview (days)"
count if age_days < 28
drop if age_days < 28

*==============================================================*
* 4. ANC contact and timing
*==============================================================*
clonevar anc_n = m14
replace anc_n = . if inlist(m14, 98, 99)
gen byte anc1 = (anc_n >= 1) if !missing(anc_n)
gen byte anc4 = (anc_n >= 4) if !missing(anc_n)
gen byte anc8 = (anc_n >= 8) if !missing(anc_n)
label variable anc1 "At least 1 ANC visit"
label variable anc4 "At least 4 ANC visits"
label variable anc8 "At least 8 ANC visits"

clonevar anc_first_mo = m13
replace anc_first_mo = . if inlist(m13, 98, 99)
gen byte anc_early = .
replace anc_early = 1 if anc_first_mo <= 3
replace anc_early = 0 if anc_first_mo >  3 & !missing(anc_first_mo)
replace anc_early = 0 if anc_n == 0
label variable anc_early "First ANC in first trimester"

gen byte anc8_early = (anc8 == 1 & anc_early == 1) if !missing(anc8, anc_early)
replace anc8_early = 0 if anc8 == 0
gen byte anc4_early = (anc4 == 1 & anc_early == 1) if !missing(anc4, anc_early)
replace anc4_early = 0 if anc4 == 0

*==============================================================*
* 5. ANC quality items
*==============================================================*
* weight: m42a (weight measured) if asked, else m42m (weight gain monitored)
local wtsrc ""
foreach c in m42a m42m {
    capture confirm numeric variable `c'
    if !_rc & "`wtsrc'" == "" {
        quietly count if !missing(`c')
        if r(N) > 0 local wtsrc `c'
    }
}
if "`wtsrc'" != "" {
    ancitem anc_q_wt `wtsrc'
    display as text "`cc': ANC weight item taken from `wtsrc'"
}
else {
    gen byte anc_q_wt = .
    display as error "`cc': no ANC weight item (m42a/m42m)"
}
label variable anc_q_wt "ANC: weight measured / weight gain monitored"

ancitem anc_q_bp    m42c
ancitem anc_q_urine m42d
ancitem anc_q_blood m42e
label variable anc_q_bp    "ANC: blood pressure measured"
label variable anc_q_urine "ANC: urine sample taken"
label variable anc_q_blood "ANC: blood sample taken"

gen byte anc_q_iron = m45 if inlist(m45, 0, 1)
replace anc_q_iron = 0 if missing(m45) & anc_n == 0
label variable anc_q_iron "Iron given or bought during pregnancy"

* tetanus protection at birth (DHS algorithm)
gen tt_preg  = cond(inrange(m1, 1, 7),  m1,  0)
gen tt_prior = cond(inrange(m1a, 1, 7), m1a, 0)
gen tt_total = tt_preg + tt_prior
gen child_age_yr = (v008 - p3) / 12
gen tt_lastyrs = 9999
replace tt_lastyrs = 0 if tt_preg >= 1
replace tt_lastyrs = m1d - child_age_yr if tt_preg == 0 & m1d < 20

gen byte anc_q_tt = 0
replace anc_q_tt = 1 if tt_preg >= 2
replace anc_q_tt = 1 if tt_total >= 2 & tt_lastyrs <= 2
replace anc_q_tt = 1 if tt_total >= 3 & tt_lastyrs <= 4
replace anc_q_tt = 1 if tt_total >= 4 & tt_lastyrs <= 9
replace anc_q_tt = 1 if tt_total >= 5
replace anc_q_tt = . if missing(m1) & missing(m1a)
label variable anc_q_tt "Protected against neonatal tetanus at birth"
gen byte anc_q_tt_inj = (tt_preg >= 1) if !missing(m1)
drop tt_preg tt_prior tt_total tt_lastyrs child_age_yr

allitems anc_q_all5, items(anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt)
allitems anc_q_all6, items(anc_q_wt anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt)
label variable anc_q_all5 "ANC quality: all 5 items (MAIN)"
label variable anc_q_all6 "ANC quality: 6 items incl. weight (sens.)"
egen anc_q_score5 = rowtotal(anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt), missing

assert anc_early  == 0 if anc_n == 0
assert anc4_early == 0 if anc4  == 0
assert anc_q_all5 == 0 if anc_n == 0
assert anc8 <= anc4 if !missing(anc8, anc4)

*==============================================================*
* 6. Delivery place (generic DHS coding + labels)
*    10-19 home ; 20-29 public ; 30-39 private ; 40-49 NGO/other ; 96 other
*==============================================================*
capture drop _m15lab
capture decode m15, gen(_m15lab)
if _rc gen _m15lab = ""
replace _m15lab = lower(_m15lab)

gen byte ins_del = .
replace ins_del = 0 if inrange(m15, 10, 19)
replace ins_del = 1 if inrange(m15, 20, 49)
replace ins_del = . if strpos(_m15lab, "en route") | strpos(_m15lab, "on the way")
label variable ins_del "Institutional delivery"

gen byte del_sector = .
replace del_sector = 0 if ins_del == 0
replace del_sector = 1 if ins_del == 1 & inrange(m15, 20, 29)
replace del_sector = 2 if ins_del == 1 & inrange(m15, 30, 39)
replace del_sector = 3 if ins_del == 1 & inrange(m15, 40, 49)
label define del_sector_lbl 0 "Home" 1 "Public" 2 "Private" 3 "NGO/other facility", replace
label values del_sector del_sector_lbl

gen byte del_level = .
replace del_level = 0 if ins_del == 0
replace del_level = 1 if ins_del == 1
replace del_level = 2 if ins_del == 1 & strpos(_m15lab, "hospital")
label define del_level_lbl 0 "Home" 1 "Primary-level facility" 2 "Hospital", replace
label values del_level del_level_lbl
label variable del_level "Level of delivery facility"

display as text _n "--- `cc': REVIEW m15 classification ---"
tab m15 del_level, m
drop _m15lab

*==============================================================*
* 6b. Skilled birth attendance
*     m3a doctor, m3b nurse/midwife, m3c auxiliary midwife (standard)
*     m3d-m3f country-specific: included if label = health professional
*==============================================================*
local sbavars m3a m3b m3c
local otherhw ""
foreach v in m3d m3e m3f m3h m3i m3j {
    capture confirm numeric variable `v'
    if !_rc {
        quietly count if !missing(`v')
        if r(N) > 0 {
            local lab : variable label `v'
            local lab = lower(`"`lab'"')
            local isprof = (strpos(`"`lab'"', "officer") | strpos(`"`lab'"', "clinical") | ///
                            strpos(`"`lab'"', "doctor")  | strpos(`"`lab'"', "nurse")    | ///
                            strpos(`"`lab'"', "midwife") | strpos(`"`lab'"', "medical"))
            local notprof = (strpos(`"`lab'"', "extension") | strpos(`"`lab'"', "community") | ///
                             strpos(`"`lab'"', "traditional") | strpos(`"`lab'"', "volunteer"))
            if `isprof' & !`notprof' & inlist("`v'", "m3d", "m3e", "m3f") local sbavars `sbavars' `v'
            else local otherhw `otherhw' `v'
        }
    }
}
display as text _n "--- `cc': REVIEW attendant classification ---"
display as text "skilled: `sbavars'"
display as text "other health/community workers: `otherhw'"
describe m3*

egen _mx = rowmax(`sbavars')
egen _nm = rowmiss(`sbavars')
gen byte sba = .
replace sba = 1 if _mx == 1
replace sba = 0 if _mx == 0 & _nm == 0
drop _mx _nm
label variable sba "Delivery assisted by skilled attendant - MAIN"

egen _mx = rowmax(m3a m3b m3c)
egen _nm = rowmiss(m3a m3b m3c)
gen byte sba_strict = .
replace sba_strict = 1 if _mx == 1
replace sba_strict = 0 if _mx == 0 & _nm == 0
drop _mx _nm
label variable sba_strict "Delivery assisted by doctor/nurse/midwife only (sens.)"

gen byte del_attend = .
replace del_attend = 5 if m3n == 1
replace del_attend = 4 if m3k == 1
replace del_attend = 3 if m3g == 1
foreach v of local otherhw {
    replace del_attend = 2 if `v' == 1
}
replace del_attend = 1 if sba == 1
label define del_attend_lbl 1 "Skilled" 2 "Other health/community worker" ///
    3 "Traditional birth attendant" 4 "Other/relative" 5 "No one", replace
label values del_attend del_attend_lbl

*==============================================================*
* 7. Newborn PNC: check, timing, provider
*==============================================================*
to_hours h_m71 m71
to_hours h_m75 m75

gen byte pnc_check = .
replace pnc_check = (m74 == 1) if ins_del == 1 & !missing(m74)
replace pnc_check = 1          if ins_del == 1 & m74 == 0 & m70 == 1
replace pnc_check = (m70 == 1) if ins_del == 0 & !missing(m70)

gen pnc_hrs = .
replace pnc_hrs = h_m75 if ins_del == 1 & m74 == 1
replace pnc_hrs = h_m71 if ins_del == 1 & m74 == 0 & m70 == 1
replace pnc_hrs = h_m71 if ins_del == 0 & m70 == 1
label variable pnc_hrs "Hours from birth to first newborn check"

gen byte pnc_any = .
replace pnc_any = 1 if m70 == 1 | m74 == 1
replace pnc_any = 0 if missing(pnc_any) & m70 == 0 ///
                     & (m74 == 0 | (missing(m74) & ins_del == 0))
label variable pnc_any "Newborn received any postnatal check"

pnctime pnc_1h  1
pnctime pnc_24h 24
pnctime pnc_2d  48
pnctime pnc_28d 671
label variable pnc_1h  "First newborn check within 1 hour"
label variable pnc_24h "First newborn check within 24 hours"

* immediate newborn care
gen byte bw_measured = .
replace bw_measured = 1 if inlist(m19a, 1, 2)
replace bw_measured = 0 if m19a == 0
label variable bw_measured "Birth weight measured"

to_hours bf_hrs m34
gen byte bf_early = (bf_hrs <= 1) if !missing(bf_hrs)
replace bf_early = 0 if missing(bf_hrs) & m4 == 94
label variable bf_early "Breastfeeding within 1 hour"

gen byte ssc_any = .
replace ssc_any = 1 if m77 == 1
replace ssc_any = 0 if inlist(m77, 0, 2)
gen byte ssc_1h = .
replace ssc_1h = 1 if ssc_any == 1 & inrange(m77a, 0, 1)
replace ssc_1h = 0 if ssc_any == 1 & m77a > 1 & !missing(m77a)
replace ssc_1h = 0 if ssc_any == 0
label variable ssc_1h "Skin-to-skin within 1 hour"

* provider: 11-19 = health professionals (generic), minus community/extension cadres by label
foreach v in m72 m76 {
    gen byte _prof_`v' = inrange(`v', 11, 19) if !missing(`v') & !inlist(`v', 98, 99)
    capture decode `v', gen(_lab)
    if !_rc {
        replace _lab = lower(_lab)
        replace _prof_`v' = 0 if _prof_`v' == 1 & (strpos(_lab, "extension") | ///
            strpos(_lab, "community") | strpos(_lab, "volunteer") | strpos(_lab, "traditional"))
        drop _lab
    }
    if "${profx_`cc'}" != "" replace _prof_`v' = 0 if inlist(`v', ${profx_`cc'})
    display as text _n "--- `cc': REVIEW provider classification (`v') ---"
    tab `v' _prof_`v', m
}
rename _prof_m72 prof71
rename _prof_m76 prof76

gen byte first_prof = .
replace first_prof = prof76 if ins_del == 1 & m74 == 1
replace first_prof = prof71 if ins_del == 1 & m74 == 0 & m70 == 1
replace first_prof = prof71 if ins_del == 0 & m70 == 1
label variable first_prof "First newborn check by health professional"

gen byte pnc_prof_any = .
replace pnc_prof_any = 0 if pnc_any == 1 ///
    & (m70 != 1 | prof71 == 0) & (m74 != 1 | prof76 == 0) ///
    & !(ins_del == 1 & missing(m74))
replace pnc_prof_any = 1 if (m70 == 1 & prof71 == 1) | (m74 == 1 & prof76 == 1)
replace pnc_prof_any = 0 if pnc_any == 0

gen byte pnc_1h_prof = .
replace pnc_1h_prof = 1 if pnc_1h == 1 & first_prof == 1
replace pnc_1h_prof = 0 if pnc_1h == 0 | first_prof == 0
label variable pnc_1h_prof "First newborn check within 1h by health professional"

*==============================================================*
* 8. Cascade
*==============================================================*
allitems c_contact,    items(anc1 ins_del)
allitems c_crude,      items(anc4 ins_del pnc_1h)
allitems c_effect,     items(anc4 anc_q_all5 ins_del pnc_1h_prof bw_measured bf_early ssc_1h)
allitems c_crude8,     items(anc8 ins_del pnc_1h)
allitems c_effect8,    items(anc8 anc_q_all5 ins_del pnc_1h_prof bw_measured bf_early ssc_1h)
allitems c_effect_q6,  items(anc4 anc_q_all6 ins_del pnc_1h_prof bw_measured bf_early ssc_1h)
allitems c_effect_sba, items(anc4 anc_q_all5 ins_del sba pnc_1h_prof bw_measured bf_early ssc_1h)
label variable c_contact "Cascade 1: Service contact"
label variable c_crude   "Cascade 2: Crude coverage"
label variable c_effect  "Cascade 3: Effective coverage"

assert c_crude  <= c_contact if !missing(c_crude, c_contact)
assert c_effect <= c_crude   if !missing(c_effect, c_crude)

gen byte c_stage = .
replace c_stage = 0 if c_contact == 0
replace c_stage = 1 if c_contact == 1 & c_crude  == 0
replace c_stage = 2 if c_crude   == 1 & c_effect == 0
replace c_stage = 3 if c_effect  == 1
label define c_stage_lbl 0 "No contact" 1 "Contact only" ///
                         2 "Crude, not effective" 3 "Effective", replace
label values c_stage c_stage_lbl

quietly count if !missing(c_effect)
if r(N) == 0 display as error "`cc': c_effect is ALL MISSING - a component was not asked (see section 0)"

display as text _n "--- `cc': cascade ---"
tab c_stage, m
tab c_stage ndeath_d1_27, row m

*==============================================================*
* 9. Keep analysis variables and save
*==============================================================*
capture decode v024, gen(region)
foreach v in m15 m72 m76 v024 {
    capture label values `v'          // country-specific labels would clash on append
}

gen str3 country = "`cc'"

local keepvars country caseid pidx midx pord p0 p3 p4 b4 p18 ///
    v001 v002 v003 v005 v008 v008a v011 v012 v013 v021 v022 v023 v024 region v025 ///
    v106 v133 v190 v191 v201 v467d m15 m14 m13 ///
    age_preg rf_age cs prev_cs preg_rank twin alive ndeath28 day0_death ndeath_d1_27 ndeath_d2_27 age_days ///
    anc_n anc1 anc4 anc8 anc_first_mo anc_early anc4_early anc8_early anc_q_* ///
    ins_del del_sector del_level sba sba_strict del_attend ///
    pnc_check pnc_hrs pnc_any pnc_1h pnc_24h pnc_2d pnc_28d bw_measured bf_hrs bf_early ///
    ssc_any ssc_1h prof71 prof76 first_prof pnc_prof_any pnc_1h_prof c_*
local keeplist ""
foreach v of local keepvars {
    capture unab _u : `v'
    if !_rc local keeplist `keeplist' `_u'
}
keep `keeplist'
compress
save "$out/`cc'_nr8_clean.dta", replace
display as result "`cc': saved, N = " _N
