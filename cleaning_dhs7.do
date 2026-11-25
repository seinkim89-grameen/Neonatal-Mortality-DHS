*======================== DHS-7 CLEANING (harmonized to DHS-8) ========================*/
//// Project : Quantifying Neonatal Survival Gains from Quality-Adjusted Perinatal Care
////           Cascades in Low- and Middle-Income Countries
//// Purpose : Clean a DHS-7 BR file so every analytic variable has the SAME name,
////           coding and definition as the DHS-8 (NR file) code -> append/pool.
//// Template: Uganda DHS-7 (UGBR7*). Other DHS-7 countries: edit SECTION 0 only.
//// Created by: Sein Kim
*========================================================================================*/

*========================================================================================*
* KEY DIFFERENCES DHS-8 NR  vs  DHS-7 BR (read before running)
*   - Unit:     NR = one row per PREGNANCY (pidx, p-vars, incl. stillbirths)
*               BR = one row per LIVE BIRTH (bidx, b-vars, full birth history)
*   - Mapping:  pidx->bidx  pord->bord  p0->b0  p3->b3  p4->b4  p5->b5  p6->b6
*               p18->b18 (CDC)  p32==1 -> all BR rows are live births
*   - Windows:  DHS-7 maternity vars (m*) = births in last 5 years
*               DHS-7 newborn PNC (m70-m78) = most recent birth in last 2 YEARS
*               -> pooled sample should use a 24-month window in BOTH rounds
*   - Country-specific codes (m3*, m15, m72/m76) differ -> SECTION 0
*========================================================================================*

clear all
set more off
set maxvar 30000

global data "M:/개인자료/data/"

*========================================================================================*
* 0. COUNTRY CONFIGURATION  (the only block to edit per country)
*    ALWAYS verify with:  label list M3A M15 M72 M76   /  codebook m3a-m3n
*========================================================================================*
global country  "UG"
global cname    "Uganda"
global file     "$data/Uganda2016/UGBR7BDT/UGBR7BFL.dta"     // change path/file
global window   24          // months before interview (24 = PNC-comparable; MAIN for pooling)

* --- Birth attendants (m3*) -------------------------------------------------------------
* Uganda DHS-7: m3a doctor, m3b nurse/midwife, m3c medical assistant/clinical officer,
*               m3d nursing aide/assistant, m3g TBA, m3h relative/friend, m3k other, m3n no one
* (Ethiopia DHS-8: m3d = health officer (skilled), m3e = HEW)
global sba_vars        "m3a m3b m3c"     // skilled (WHO/DHS-report definition for Uganda)
global sba_strict_vars "m3a m3b"         // doctor + nurse/midwife only (sens.)
global ohw_vars        "m3d"             // other health worker  (= HEW category in Ethiopia)
global tba_var         "m3g"
global rel_vars        "m3h m3k"         // relative/friend, other
global none_var        "m3n"

* --- Provider of newborn check (m72 / m76) ----------------------------------------------
* Uganda DHS-7 (VERIFY): 11 doctor, 12 nurse/midwife, 13 medical assistant/clinical officer,
*                        14 nursing aide, 21 TBA, 22 CHW/VHT, 96 other
global prof_codes "11, 12, 13"

* --- Place of delivery (m15) ------------------------------------------------------------
* Generic DHS ranges: 10-19 home, 20-29 public, 30-39 private medical, 40-96 NGO/other.
* Hospital vs lower level is read from the value label (contains "hospital").
* Codes listed here are FORCED to secondary level (e.g. Uganda HC IV has theatre):
global m15_force_secondary ""            // e.g. "22" if HC IV should count as secondary


*========================================================================================*
* 1. LOAD, ID, VARIABLE INVENTORY
*========================================================================================*
use "$file", clear
* BR: one row per live birth (full birth history). unique id: caseid + bidx
isid caseid bidx

preserve
describe, replace clear
keep name varlab vallab type
export delimited using "$data/Varnames/${country}7_dhs_variables.txt", delimiter(tab) replace
restore

* --- CDC dates: build them if this DHS-7 file lacks b18 / v008a (older 7.x files) -------
* CDC = days since 31 Dec 1899
capture confirm variable b18
if _rc {
    display as error "b18 not found -> constructed from b1/b2/b17"
    gen long b18 = mdy(b1, b17, b2) - mdy(12, 31, 1899)
}
capture confirm variable v008a
if _rc {
    display as error "v008a not found -> constructed from v006/v016/v007"
    gen long v008a = mdy(v006, v016, v007) - mdy(12, 31, 1899)
}

* windows check: are m-vars only for last 5 yrs, PNC only for last 2 yrs?
gen _mo_ago = v008 - b3
tabstat _mo_ago if !missing(m15), stat(min max n)        // expect max ~59
tabstat _mo_ago if !missing(m70), stat(min max n)        // expect max ~23
tabstat _mo_ago if !missing(m14), stat(min max n)
tab bidx if !missing(m14) & _mo_ago < 60                 // ANC only for most recent birth?
drop _mo_ago


*========================================================================================*
* 00. PREGNANCY-RELATED RISK FACTORS (computed on the FULL birth history)
*========================================================================================*
* Mother's age at index birth
gen age_preg = int((b3 - v011)/12)
gen rf_age   = (age_preg < 20 | age_preg > 35) if !missing(age_preg)
label variable rf_age "Age <20 or >35 at index pregnancy"

* C-section at each birth (m15 missing = no maternity data -> missing)
gen cs = (m17 == 1) if !missing(m15)
label variable cs "C-section at this birth"

* Order births oldest -> newest within woman (bidx 1 = most recent)
sort caseid b3 bidx

* Previous C-section: births with maternity data (last 5 years in DHS-7)
by caseid: gen _cs_cum = sum(cs == 1)
gen prev_cs = (_cs_cum - (cs == 1)) > 0
label define yn 0 "No" 1 "Yes", replace
label values prev_cs yn
label variable prev_cs "Previous C-section (5-yr maternity window; unknown = No)"
drop _cs_cum

* HARMONIZED version: only births in last 36 months count (= DHS-8 NR window)
gen cs36 = cs if (v008 - b3) < 36
by caseid: gen _cs36_cum = sum(cs36 == 1)
gen prev_cs36 = (_cs36_cum - (cs36 == 1)) > 0
label values prev_cs36 yn
label variable prev_cs36 "Previous C-section, 36-mo window (POOLING; = prev_cs in DHS-8)"
drop _cs36_cum cs36

gsort caseid -b3 bidx
by caseid: gen preg_rank = _n
tab prev_cs if preg_rank == 1, m


*========================================================================================*
* 1. ANALYTIC SAMPLE: most recent live birth, INCLUDING TWINS
*========================================================================================*
* 1a. live births only: every BR row is a live birth
gen liveatbirth = 1
label variable liveatbirth "Live birth (all BR rows)"

* 1b. multiple-birth flag
gen twin = (b0 > 0) if !missing(b0)
label variable twin "Multiple birth (twin/triplet)"

* 1c. most recent live birth per woman, keeping all children of that delivery
bysort caseid: egen _lastbirth = max(b18)
keep if b18 == _lastbirth
drop _lastbirth

* 1d. window (harmonized with DHS-8: apply the same $window there)
keep if (v008 - b3) < $window
count if missing(midx)                   // should be 0 within the 5-yr maternity window

* checks
tab bidx twin, m
bysort caseid: gen _n_child = _N
tab _n_child twin, m
assert twin == 1 if _n_child > 1
drop _n_child


*========================================================================================*
* 2. TWINS: copy PREGNANCY-level answers to the co-twin
*    DHS-7 records ANC for the most recent birth -> co-twin often missing.
*    Do NOT copy CHILD-level items (m19, m34, m70-m78, b5/b6).
*    m42m (DHS-8 weight-gain monitored) does not exist -> m42a (weighed)
*========================================================================================*
local preglevel m1 m1a m1d m13 m14 m42a m42c m42d m42e m45 ///
                m15 m17 m2a m2b m2c m2d m2e m2g m2k m2n ///
                m3a m3b m3c m3d m3e m3g m3h m3k m3n

local preg_ok ""
foreach v of local preglevel {
    capture confirm variable `v'
    if !_rc local preg_ok `preg_ok' `v'
    else display as text "`v' not in file - skipped"
}

foreach v of local preg_ok {
    quietly count if twin == 1 & missing(`v')
    if r(N) > 0 display as text "`v': missing for " r(N) " twin records"
}

foreach v of local preg_ok {
    bysort caseid b18 (`v'): gen _fill = `v'[1]
    replace `v' = _fill if missing(`v') & twin == 1
    drop _fill
}

foreach v of local preg_ok {
    bysort caseid b18: egen _sd = sd(`v')
    quietly count if twin == 1 & _sd > 0 & !missing(_sd)
    if r(N) > 0 display as error "`v': twins disagree in " r(N) " records - inspect"
    drop _sd
}


*========================================================================================*
* 3. OUTCOME: neonatal death (0-27 days)
*    b6 codes identical to p6: 1xx days, 2xx months, 3xx years; x98/x99 DK
*========================================================================================*
clonevar alive = b5

gen ndeath28 = .
replace ndeath28 = 1 if alive == 0 & inrange(b6, 100, 127)
replace ndeath28 = 0 if alive == 0 & inrange(b6, 128, 130)
replace ndeath28 = 0 if alive == 0 & inrange(b6, 201, 297)
replace ndeath28 = 0 if alive == 0 & inrange(b6, 301, 397)
replace ndeath28 = 1 if alive == 0 & inlist(b6, 198, 199, 200)
replace ndeath28 = 0 if alive == 1

label define ndeath28 0 "survived neonatal period" 1 "neonatal death", replace
label values ndeath28 ndeath28
label variable ndeath28 "Neonatal death (0-27 days)"

gen ndeath_d1_27 = ndeath28
replace ndeath_d1_27 = . if alive == 0 & b6 == 100
label variable ndeath_d1_27 "Neonatal death day 1-27 (MAIN; day-0 deaths excluded)"

gen ndeath_d2_27 = ndeath28
replace ndeath_d2_27 = . if alive == 0 & inlist(b6, 100, 101)
label variable ndeath_d2_27 "Neonatal death day 2-27 (sens.)"

* censoring: exclude ALL births < 28 days before interview
gen age_days = v008a - b18
label variable age_days "Child's age at interview (days)"
count if age_days < 28
drop if age_days < 28

tab ndeath28 alive, m


*========================================================================================*
* 4. ANC: contact
*========================================================================================*
clonevar anc_n = m14
replace  anc_n = . if inlist(m14, 98, 99)
label variable anc_n "Number of ANC visits (DK = missing)"

gen anc1 = (anc_n >= 1) if !missing(anc_n)
label variable anc1 "At least 1 ANC visit"
gen anc4 = (anc_n >= 4) if !missing(anc_n)
label variable anc4 "At least 4 ANC visits (sens.)"
gen anc8 = (anc_n >= 8) if !missing(anc_n)
label variable anc8 "At least 8 ANC visits (MAIN, WHO 2016)"

/* TIMING - not used (m13 AVAILABLE in DHS-7, same coding as DHS-8) */


*========================================================================================*
* 5. ANC QUALITY ITEMS (Cooper et al.)
*    DK -> missing ; no ANC -> 0
*========================================================================================*
capture program drop ancitem
program define ancitem
    args newvar oldvar
    gen `newvar' = `oldvar' if inlist(`oldvar', 0, 1)
    replace `newvar' = 0 if anc_n == 0
end

* Weight: DHS-7 asks "weighed" (m42a); DHS-8 asks "weight gain monitored" (m42m).
* Same harmonized name, flagged by anc_wt_source for sensitivity analyses.
ancitem anc_q_wtgain  m42a
label variable anc_q_wtgain "ANC: weight measured (DHS-7 m42a) / weight-gain monitored (DHS-8 m42m)"

//gen byte anc_wt_source = 1
//label define anc_wt_source 1 "DHS-7 m42a weighed" 2 "DHS-8 m42m weight gain monitored", replace
//label values anc_wt_source anc_wt_source

ancitem anc_q_bp      m42c
label variable anc_q_bp "ANC: blood pressure measured"
ancitem anc_q_urine   m42d
label variable anc_q_urine "ANC: urine sample taken"
ancitem anc_q_blood   m42e
label variable anc_q_blood "ANC: blood sample taken"

gen anc_q_iron = m45 if inlist(m45, 0, 1)
replace anc_q_iron = 0 if missing(m45) & anc_n == 0
label variable anc_q_iron "Iron tablets/syrup given or bought during pregnancy"

* Tetanus protection at birth (DHS algorithm) - identical to DHS-8, p3 -> b3
gen tt_preg  = cond(inrange(m1, 1, 7),  m1,  0)
gen tt_prior = cond(inrange(m1a, 1, 7), m1a, 0)
gen tt_total = tt_preg + tt_prior

gen child_age_yr = (v008 - b3) / 12
gen tt_lastyrs = 9999
replace tt_lastyrs = 0 if tt_preg >= 1
replace tt_lastyrs = m1d - child_age_yr if tt_preg == 0 & m1d < 20

gen anc_q_tt = 0
replace anc_q_tt = 1 if tt_preg >= 2
replace anc_q_tt = 1 if tt_total >= 2 & tt_lastyrs <= 2
replace anc_q_tt = 1 if tt_total >= 3 & tt_lastyrs <= 4
replace anc_q_tt = 1 if tt_total >= 4 & tt_lastyrs <= 9
replace anc_q_tt = 1 if tt_total >= 5
replace anc_q_tt = . if missing(m1) & missing(m1a)
label variable anc_q_tt "Protected against neonatal tetanus at birth"

gen anc_q_tt_inj = (tt_preg >= 1) if !missing(m1)
label variable anc_q_tt_inj "At least 1 tetanus injection during pregnancy (alt.)"

drop tt_preg tt_prior tt_total tt_lastyrs child_age_yr

* Composites: 1 if all items == 1 ; 0 if ANY item == 0 ; missing otherwise
capture program drop allitems
program define allitems
    syntax newvarname, items(varlist)
    tempvar mn nmiss
    egen `mn'    = rowmin(`items')
    egen `nmiss' = rowmiss(`items')
    gen `varlist' = .
    replace `varlist' = 1 if `mn' == 1 & `nmiss' == 0
    replace `varlist' = 0 if `mn' == 0
end

allitems anc_q_all6m, items(anc_q_wtgain anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt)
label variable anc_q_all6m "ANC quality: all 6 items (weight item = m42a in DHS-7)"

egen anc_q_score6 = rowtotal(anc_q_wtgain anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt), missing
label variable anc_q_score6 "Number of ANC quality items received (0-6)"

capture drop anc4_q6
gen byte anc4_q6 = .
replace anc4_q6 = 1 if anc4 == 1 & anc_q_all6m == 1
replace anc4_q6 = 0 if anc4 == 0 | anc_q_all6m == 0
label variable anc4_q6 "4+ ANC visits AND all 6 quality items (MAIN)"

* Ultrasound: NOT collected in DHS-7 -> cannot be harmonized
lookfor ultrasound


*========================================================================================*
* 6. Labels and checks
*========================================================================================*
label define yesno 0 "No" 1 "Yes", replace
label values twin anc1 anc4 anc8 anc_q_wtgain anc_q_bp anc_q_urine ///
             anc_q_blood anc_q_iron anc_q_tt anc_q_tt_inj anc_q_all6m anc4_q6 yesno

tab1 anc1 anc4 anc8, m
tab1 anc_q_wtgain anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt anc_q_all6m, m
assert anc8 <= anc4 if !missing(anc8, anc4)
tab twin ndeath28, row m


*========================================================================================*
* 7. DELIVERY: place and attendant
*========================================================================================*
label list `: value label m15'                            // VERIFY codes for this country

capture drop ins_del del_type del_level
gen byte ins_del = .
replace ins_del = 0 if inrange(m15, 10, 19)               // home
replace ins_del = 1 if inrange(m15, 20, 96)               // any facility incl. "other" (as DHS-8)
label variable ins_del "Institutional delivery"
label define ins_del_lbl 0 "Home delivery" 1 "Institutional delivery", replace
label values ins_del ins_del_lbl

* hospital vs lower level from the value label text
capture drop _m15s _hosp
decode m15, gen(_m15s)
replace _m15s = lower(_m15s)
gen byte _hosp = strpos(_m15s, "hospital") > 0
if "$m15_force_secondary" != "" {
    replace _hosp = 1 if inlist(m15, $m15_force_secondary)
}

gen byte del_type = .
replace del_type = 0 if inrange(m15, 10, 19)
replace del_type = 1 if inrange(m15, 20, 29) &  _hosp
replace del_type = 2 if inrange(m15, 20, 29) & !_hosp
replace del_type = 3 if inrange(m15, 30, 39) &  _hosp
replace del_type = 4 if inrange(m15, 30, 39) & !_hosp
replace del_type = 5 if inrange(m15, 40, 96)
label variable del_type "Type of delivery place"
label define del_type_lbl 0 "Home" 1 "Government hospital" 2 "Government health center/post" ///
    3 "Private hospital" 4 "Private clinic/medical sector" 5 "NGO facility / other", replace
label values del_type del_type_lbl
tab m15 del_type, m                                       // VERIFY: every code lands correctly
* NOTE Uganda: "private hospital/clinic" is one code -> classified as private hospital
drop _m15s _hosp

gen byte del_level = .
replace del_level = 0 if del_type == 0
replace del_level = 1 if inlist(del_type, 2, 4, 5)
replace del_level = 2 if inlist(del_type, 1, 3)
label variable del_level "Level of delivery facility"
label define del_level_lbl 0 "Home" 1 "Primary-level facility" 2 "Secondary-level facility", replace
label values del_level del_level_lbl

*--------------------------------------------------------------------------------------*
* Skilled birth attendance (country-specific provider list from SECTION 0)
*   1 = any skilled ; 0 = all skilled items "no" ; missing otherwise
*--------------------------------------------------------------------------------------*
capture program drop anyyes
program define anyyes
    args newvar vlist
    gen byte `newvar' = .
    gen byte _allno = 1
    foreach v of local vlist {
        replace `newvar' = 1 if `v' == 1
        replace _allno = 0 if `v' != 0
    }
    replace `newvar' = 0 if missing(`newvar') & _allno == 1
    drop _allno
end

anyyes sba        "$sba_vars"
label variable sba "Delivery assisted by skilled attendant - MAIN (country list)"
anyyes sba_strict "$sba_strict_vars"
label variable sba_strict "Delivery assisted by doctor/nurse/midwife only (sens.)"

* Highest-level attendant (codes harmonized with DHS-8; 2 = HEW in ETH, nursing aide in UGA)
gen byte del_attend = .
replace del_attend = 5 if $none_var == 1
foreach v of global rel_vars {
    replace del_attend = 4 if `v' == 1
}
replace del_attend = 3 if $tba_var == 1
foreach v of global ohw_vars {
    replace del_attend = 2 if `v' == 1
}
replace del_attend = 1 if sba == 1
label define del_attend_lbl 1 "Skilled attendant" 2 "Other health worker (HEW/aide)" ///
    3 "Traditional birth attendant" 4 "Other/relative" 5 "No one", replace
label values del_attend del_attend_lbl
label variable del_attend "Highest-level birth attendant"

label values sba sba_strict yesno
tab1 sba sba_strict del_attend, m
tab sba ins_del, row m
count if sba == 1 & ins_del == 0
count if sba == 0 & ins_del == 1
assert sba_strict <= sba if !missing(sba, sba_strict)


*========================================================================================*
* 8. NEWBORN PNC: check, timing, provider, immediate care
*    DHS-7: m70-m76 asked for the most recent birth in the last 2 years
*========================================================================================*
tab m71, nolabel
tab m75, nolabel
tab m4 if missing(m34), m                   // m4 == 94 never breastfed?
tab m19 if m19 >= 9000, m                    // 9996 not weighed / 9998 DK
tab m77, m nolabel                           // DHS-7: 0 no, 1 yes, 8 DK (no 2/3 categories)

* Are PNC items asked for children who died? (if not -> differential missingness)
tab alive m70, m
tab alive m74 if ins_del == 1, m

* Time-code converter -> hours (same as DHS-8)
capture program drop to_hours
program define to_hours
    args newvar oldvar
    gen `newvar' = .
    replace `newvar' = 0                       if `oldvar' == 0
    replace `newvar' = `oldvar' - 100          if inrange(`oldvar', 100, 197)
    replace `newvar' = (`oldvar' - 200) * 24   if inrange(`oldvar', 200, 298)
    replace `newvar' = (`oldvar' - 300) * 168  if inrange(`oldvar', 300, 398)
end

to_hours h_m71 m71
to_hours h_m75 m75

gen m70_c = m70 if inlist(m70, 0, 1)
gen m74_c = m74 if inlist(m74, 0, 1)

gen     pnc_check = .
replace pnc_check = 1 if m70_c == 1 | m74_c == 1
replace pnc_check = 0 if ins_del == 0 & m70_c == 0
replace pnc_check = 0 if ins_del == 1 & m74_c == 0 & m70_c == 0
label variable pnc_check "Newborn received a postnatal check (DK/missing = missing)"

gen     pnc_hrs = .
replace pnc_hrs = h_m75 if ins_del == 1 & m74 == 1
replace pnc_hrs = h_m71 if ins_del == 1 & m74 == 0 & m70 == 1
replace pnc_hrs = h_m71 if ins_del == 0 & m70 == 1
label variable pnc_hrs "Hours from birth to first newborn check (no check / DK = missing)"

tab ins_del pnc_check, m
tab pnc_check if !missing(pnc_hrs)
summ pnc_hrs, detail

capture program drop pnctime
program define pnctime
    args newvar maxh
    gen `newvar' = .
    replace `newvar' = 1 if pnc_check == 1 & pnc_hrs <= `maxh' & !missing(pnc_hrs)
    replace `newvar' = 0 if pnc_check == 1 & pnc_hrs >  `maxh' & !missing(pnc_hrs)
    replace `newvar' = 0 if pnc_check == 0
end

pnctime pnc_1h   1
pnctime pnc_24h  24
pnctime pnc_2d   48
pnctime pnc_28d  671
label variable pnc_1h  "First newborn check within 1 hour (<=1h)"
label variable pnc_24h "First newborn check within 24 hours"
label variable pnc_2d  "First newborn check within 2 days"
label variable pnc_28d "First newborn check within 28 days (day 0-27)"

*--------------------------------------------------------------------------------------*
* Immediate newborn care
*--------------------------------------------------------------------------------------*
* (a) birth weight measured
*     DHS-7: not weighed is coded in m19 (9996); m19a only for weighed babies
gen bw_measured = .
replace bw_measured = 1 if inlist(m19a, 1, 2) | (m19 < 9000 & !missing(m19))
replace bw_measured = 0 if m19 == 9996 | m19a == 0
label variable bw_measured "Birth weight measured (card or recall; DK = missing)"

* (b) early breastfeeding
to_hours bf_hrs m34
gen bf_early = (bf_hrs <= 1) if !missing(bf_hrs)
replace bf_early = 0 if missing(bf_hrs) & m4 == 94
label variable bf_early "Breastfeeding started within 1 hour (<=1h)"

* (c) skin-to-skin (DHS-7 question already specifies bare skin: 0/1/8)
gen     ssc_any = .
replace ssc_any = 1 if m77 == 1
replace ssc_any = 0 if m77 == 0
label variable ssc_any "Skin-to-skin contact (bare skin) after birth"
* ssc_1h: NOT AVAILABLE in DHS-7 (no m77a timing)

* (d) provider of the FIRST check
gen prof71 = inlist(m72, $prof_codes) if !missing(m72) & !inlist(m72, 98, 99)
gen prof76 = inlist(m76, $prof_codes) if !missing(m76) & !inlist(m76, 98, 99)

gen     first_prof = .
replace first_prof = prof76 if ins_del == 1 & m74 == 1
replace first_prof = prof71 if ins_del == 1 & m74 == 0 & m70 == 1
replace first_prof = prof71 if ins_del == 0 & m70 == 1

gen pnc_prof_any = .
replace pnc_prof_any = 0 if pnc_check == 1 & missing(pnc_prof_any) ///
    & (m70 != 1 | prof71 == 0) ///
    & (m74 != 1 | prof76 == 0) ///
    & !(ins_del == 1 & missing(m74))
replace pnc_prof_any = 1 if (m70 == 1 & prof71 == 1) | (m74 == 1 & prof76 == 1)
label variable pnc_prof_any "Any newborn check by skilled provider"
label variable first_prof   "First newborn check by skilled provider"

gen byte pnc_1h_prof = .
replace pnc_1h_prof = 1 if pnc_1h == 1 & first_prof == 1
replace pnc_1h_prof = 0 if pnc_1h == 0 | first_prof == 0
label variable pnc_1h_prof "First newborn check within 1h by skilled provider"

* Immediate postpartum quality: 5 items (items 2+3 jointly in pnc_1h_prof)
allitems pp_q_all5, items(bw_measured pnc_1h_prof bf_early ssc_any)
label variable pp_q_all5 "Immediate postpartum: all 5 items (MAIN)"

egen pp_q_score5 = rowtotal(bw_measured pnc_1h first_prof bf_early ssc_any), missing
label variable pp_q_score5 "Immediate postpartum items received (0-5)"

/* Content of check in first 2 days: AVAILABLE in DHS-7 (m78a-e, same items as DHS-8)
tab m78a pnc_check, m
capture program drop pncitem
program define pncitem
    args newvar oldvar
    gen `newvar' = `oldvar' if inlist(`oldvar', 0, 1)
    replace `newvar' = 0 if pnc_check == 0
end
pncitem nb_cord      m78a
pncitem nb_temp      m78b
pncitem nb_danger    m78c
pncitem nb_bfcounsel m78d
pncitem nb_bfobserve m78e
allitems nb_all5, items(nb_cord nb_temp nb_danger nb_bfcounsel nb_bfobserve)
egen nb_score5 = rowtotal(nb_cord nb_temp nb_danger nb_bfcounsel nb_bfobserve), missing
*/

/* Cord care / bathing (mnb*): NOT AVAILABLE in DHS-7 */


*========================================================================================*
* 9. PERINATAL CARE CASCADE (2 stages) - identical to DHS-8
*========================================================================================*
foreach v in anc4 ins_del anc_q_all6m bw_measured pnc_1h_prof bf_early ssc_any {
    capture confirm variable `v'
    if _rc {
        display as error "`v' not found"
        exit 111
    }
    assert inlist(`v', 0, 1, .)
}

capture drop c_crude c_effect c_stage
allitems c_crude, items(anc4 ins_del)
label variable c_crude "Cascade 1: Crude coverage (ANC4+ & facility delivery)"

allitems c_effect, items(anc4 anc_q_all6m ins_del bw_measured pnc_1h_prof bf_early ssc_any)
label variable c_effect "Cascade 2: Effective coverage (ANC4+ 6 items & facility & 5 PP items)"

assert c_effect <= c_crude if !missing(c_effect, c_crude)

gen byte c_stage = .
replace c_stage = 0 if c_crude == 0
replace c_stage = 1 if c_crude == 1 & c_effect == 0
replace c_stage = 2 if c_effect == 1
label define c_stage_lbl 0 "Not crude" 1 "Crude, not effective" 2 "Effective", replace
label values c_stage c_stage_lbl
label variable c_stage "Highest cascade stage reached"


*========================================================================================*
* 10. Descriptives and missingness
*========================================================================================*
tab1 c_crude c_effect c_stage, m

foreach v in anc4 ins_del {
    quietly count if missing(c_crude) & missing(`v')
    display as text "crude missing due to `v': " r(N)
}
foreach v in anc4 anc_q_all6m ins_del bw_measured pnc_1h_prof bf_early ssc_any {
    quietly count if c_crude == 1 & missing(c_effect) & missing(`v')
    display as text "effective missing (among crude==1) due to `v': " r(N)
}

tab c_stage ndeath_d1_27, row m
tab c_stage ndeath28,     row m


*========================================================================================*
* 11. Survey design (single country)
*========================================================================================*
gen wt = v005 / 1000000
svyset v021 [pw = wt], strata(v022) singleunit(centered)
svy: tab c_stage, ci


*========================================================================================*
* 12. HARMONIZED IDENTIFIERS + SAVE FOR POOLING
*     The DHS-8 file needs the matching block (see SECTION 13)
*========================================================================================*
gen str3 country   = "$country"
gen byte dhs_round = 7
gen int  svy_year  = v007
gen byte birth_id  = bidx                  // DHS-8: pidx
clonevar sex = b4                          // DHS-8: p4
gen long dob_cmc   = b3                    // DHS-8: p3
gen long dob_cdc   = b18                   // DHS-8: p18

keep country dhs_round svy_year caseid birth_id                          ///
     v001 v002 v003 v005 v021 v022 v024 v025 v008 v008a v012 v106 v190   ///
     sex dob_cmc dob_cdc twin age_preg rf_age prev_cs prev_cs36          ///
     alive ndeath28 ndeath_d1_27 ndeath_d2_27 age_days                    ///
     anc_n anc1 anc4 anc8 anc_q_wtgain anc_wt_source anc_q_bp anc_q_urine ///
     anc_q_blood anc_q_iron anc_q_tt anc_q_tt_inj anc_q_all6m anc_q_score6 anc4_q6 ///
     ins_del del_type del_level sba sba_strict del_attend                 ///
     pnc_check pnc_hrs pnc_1h pnc_24h pnc_2d pnc_28d                      ///
     bw_measured bf_early ssc_any first_prof pnc_prof_any pnc_1h_prof     ///
     pp_q_all5 pp_q_score5 c_crude c_effect c_stage wt

order country dhs_round svy_year caseid birth_id
compress
save "$data/Harmonized/${country}7_harmonized.dta", replace


*========================================================================================*
* 13. TEMPLATE: matching block for the DHS-8 do-file + pooling
*========================================================================================*
/* --- add to the END of the DHS-8 do-file (Ethiopia example) ---------------------------
   * before section 1: harmonize the window with DHS-7
   keep if (v008 - p3) < 24          // UNCOMMENT the optional line in section 1c

   gen prev_cs36    = prev_cs        // NR already = 36-month window
   gen byte anc_wt_source = 2
   label define anc_wt_source 1 "DHS-7 m42a weighed" 2 "DHS-8 m42m weight gain monitored", replace
   label values anc_wt_source anc_wt_source
   gen str3 country   = "ET"
   gen byte dhs_round = 8
   gen int  svy_year  = v007
   gen byte birth_id  = pidx
   clonevar sex       = p4
   gen long dob_cmc   = p3
   gen long dob_cdc   = p18
   * relabel del_attend / sba to the harmonized labels used above
   keep  <same varlist as SECTION 12>
   save "$data/Harmonized/ET8_harmonized.dta", replace

   --- POOLING ------------------------------------------------------------------------
   clear
   local files : dir "$data/Harmonized" files "*_harmonized.dta"
   foreach f of local files {
       append using "$data/Harmonized/`f'"
   }
   isid country dhs_round caseid birth_id

   * unique strata/PSU across surveys
   egen strata_p = group(country dhs_round v022)
   egen psu_p    = group(country dhs_round v021)
   * Optional: rescale weights so each survey contributes equally (or by births)
   bysort country dhs_round: egen _sw = total(wt)
   gen wt_eq = wt / _sw * 1000
   drop _sw
   svyset psu_p [pw = wt], strata(strata_p) singleunit(centered)
   svy: tab c_stage dhs_round, col ci
*/
