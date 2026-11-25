*======================== DHS CLEANING========================*/  
//// Date : OCT 6, 2026 ////
//// Project name : Quantifying Neonatal Survival Gains from Quality-Adjusted Perinatal Care Cascades in Low- and Middle-Income Countries
//// Created by: Sein Kim ///
//// Revised : 
*=============================================================*/  

// 0. Survey rounds 
*==============================================================*
// DHS 8 - we will use NR file, DHS 7 - used BR file 
*==============================================================*

// 1. Ethiopia, DHS8

clear all
set more off
set maxvar 30000

global data "M:/개인자료/data/"

use "$data/Ethiopia2425/ETNR8ADT/ETNR8AFL.dta"  //change the route if you are in diff comp. 
* obs per mother-birth cases (multiple mothers have multiple rows for baby)
 

preserve
describe, replace clear            // dataset becomes: position, name, type, format, vallab, varlab
keep name varlab vallab type       // keep what you need

export delimited using "$data/Varnames/ETH8_dhs_variables.txt", delimiter(tab) replace
restore 
 
// 0. Survey rounds
*==============================================================*
// DHS 8 - NR file ; DHS 7 - BR file
*==============================================================*

// 1. Ethiopia, DHS8
use "$data/Ethiopia2425/ETNR8ADT/ETNR8AFL.dta", clear
* NR: one row per pregnancy outcome in the 3 years before the survey
* unique id: caseid + pidx
isid caseid pidx
 
*ANC가 마지막 출생에만 있는지 check 
gen _mo_ago = v008 - p3
tab _mo_ago if p32==1, m
tab pidx if p32==1 & !missing(m14)     
drop _mo_ago
* NR: one row per pregnancy outcome in the 36 months before the survey

// 00. Pregnancy-related risk factors  
*==============================================================*
* Mothers' age  
gen age_preg = int((p3 - v011)/12)
gen rf_age   = (age_preg < 20 | age_preg > 35) if !missing(age_preg)
label variable rf_age "Age <20 or >35 at index pregnancy"
 
* Prior history: sort chronologically within woman
sort caseid pord

* Previous C-section (only births with maternity data count)
* C-section at each pregnancy (home births = no, unknown place = missing)
gen cs = (m17 == 1) if !missing(m15)
label variable cs "C-section at this pregnancy"

* Order pregnancies oldest -> newest within woman
sort caseid p3 pidx

* Running count of known C-sections up to and including this pregnancy
* (cs==1 is false when cs is missing, so unknown counts as no CS)
by caseid: gen _cs_cum = sum(cs == 1)

* Previous C-section = any known CS BEFORE this pregnancy
gen prev_cs = (_cs_cum - (cs == 1)) > 0
label define yn 0 "No" 1 "Yes", replace
label values prev_cs yn
label variable prev_cs "Previous C-section (unknown/no earlier pregnancy = No)"
drop _cs_cum

* Most recent pregnancy = index pregnancy
gsort caseid -p3 -pidx
by caseid: gen preg_rank = _n

tab prev_cs if preg_rank == 1, m

*==============================================================*
* 1. ANALYTIC SAMPLE: most recent live birth, INCLUDING TWINS
*==============================================================*
* 1a. live births only
codebook midx p32, tab(10)               // midx : index to birth history, p32 == 1 is "live birth"
drop if missing(midx) | midx == 0        // not a live birth (stillbirth, miscarriage, abortion)
clonevar liveatbirth = p32
keep if p32 == 1                 // live birth (reclassified: cried/moved/breathed)
assert !missing(midx) & midx > 0

* 1b. multiple-birth flag
gen twin = (p0 > 0) if !missing(p0)      // p0: pregnancy is multiple
label variable twin "Multiple birth (twin/triplet)"

* 1c. most recent live birth per woman, keeping all children of that delivery
*     (twins share the same birth date; midx==1 alone would drop the co-twin)
bysort caseid: egen _lastbirth = max(p18)          // p18 = birth date (CDC, day precision)
keep if p18 == _lastbirth
drop _lastbirth

* checks
tab midx twin, m                         // singletons: midx==1; twins: midx 1 and 2
bysort caseid: gen _n_child = _N
tab _n_child twin, m                     // women with >1 row should all be twins
assert twin == 1 if _n_child > 1
drop _n_child

* OPTIONAL: harmonize the window with DHS-7 (PNC asked for births in last 2 years)
* keep if (v008 - p3) < 24

*==============================================================*
* 2. TWINS: copy PREGNANCY-level answers to the co-twin
*    ANC and delivery refer to the same pregnancy -> identical for twins.
*    Do NOT copy CHILD-level items (m19 weight, m34 breastfeeding,
*    m70-m78 newborn checks, p5/p6 survival) - those differ by child.
*==============================================================*
local preglevel m1 m1a m1d m13 m14 m42c m42d m42e m42m m45 ///
                m15 m17 m2a m2b m2c m2d m2e m2g m2k m2n ///
				 m3a m3b m3c m3d m3e m3g m3k m3n

* how often are these missing for one twin only? (before filling)
foreach v of local preglevel {
    quietly count if twin == 1 & missing(`v')
    if r(N) > 0 display as text "`v': missing for " r(N) " twin records"
}

foreach v of local preglevel {
    bysort caseid p18 (`v'): gen _fill = `v'[1]     // first non-missing value within the delivery
    replace `v' = _fill if missing(`v') & twin == 1
    drop _fill
}

* sanity check: twins of the same delivery should now agree
foreach v of local preglevel {
    bysort caseid p18: egen _sd = sd(`v')
    quietly count if twin == 1 & _sd > 0 & !missing(_sd)
    if r(N) > 0 display as error "`v': twins disagree in " r(N) " records - inspect"
    drop _sd
}


*==============================================================*
* 3. OUTCOME: neonatal death (0-27 days)
*    p6 codes: 1xx days, 2xx months, 3xx years;
*              198/199, 298/299, 398/399 = unit known, number DK; 997/998 = DK
*==============================================================*
clonevar alive = p5                      // child is CURRENTLY alive

gen ndeath28 = .
replace ndeath28 = 1 if alive == 0 & inrange(p6, 100, 127)     // died day 0-27
replace ndeath28 = 0 if alive == 0 & inrange(p6, 128, 130)     // died day 28-30
replace ndeath28 = 0 if alive == 0 & inrange(p6, 201, 297)     // died at 1+ months
replace ndeath28 = 0 if alive == 0 & inrange(p6, 301, 397)     // died at 1+ years
replace ndeath28 = 1 if alive == 0 & inlist(p6, 198, 199, 200) // first month, exact day unknown -> neonatal (main)
replace ndeath28 = 0 if alive == 1                             // alive at interview
* remaining deaths (298/299, 398/399, 997/998) stay missing - age at death unknown

label define ndeath28 0 "survived neonatal period" 1 "neonatal death"
label values ndeath28 ndeath28
label variable ndeath28 "Neonatal death (0-27 days)"

* flag the ambiguous deaths for a sensitivity analysis (set them to missing)
/*gen ndeath_ambig = (alive == 0 & inlist(p6, 198, 199, 200))
//label variable ndeath_ambig "Death in first month, exact day unknown"

gen ndeath28_noambig = ndeath28
replace ndeath28_noambig = . if ndeath_ambig == 1
label variable ndeath28_noambig "Neonatal death 0-27d (ambiguous first-month deaths = missing; sens.)"
*/


gen ndeath_d1_27 = ndeath28
replace ndeath_d1_27 = . if alive == 0 & p6 == 100
label variable ndeath_d1_27 "Neonatal death day 1-27 (MAIN; day-0 deaths excluded)"

gen ndeath_d2_27 = ndeath28
replace ndeath_d2_27 = . if alive == 0 & inlist(p6, 100, 101)
label variable ndeath_d2_27 "Neonatal death day 2-27 (sens.)"


*--------------------------------------------------------------*
* censoring: exclude ALL births < 28 days before interview
* (alive or dead), so every baby had a full 28 days at risk
*--------------------------------------------------------------*
gen age_days = v008a - p18               // interview CDC - birth CDC
label variable age_days "Child's age at interview (days)"
count if age_days < 28                   // report this number in the methods
drop if age_days < 28

tab ndeath28 alive, m                    // every row should be 0/1 or a documented missing

*==============================================================*
* 4. ANC: contact and timing
*    Rule: DK (98) / missing (99) -> missing; no ANC -> 0 for dependent items
*==============================================================*
clonevar anc_n = m14
replace  anc_n = . if inlist(m14, 98, 99)
label variable anc_n "Number of ANC visits (DK = missing)"

gen anc1 = (anc_n >= 1) if !missing(anc_n)
label variable anc1 "At least 1 ANC visit"

gen anc4 = (anc_n >= 4) if !missing(anc_n)
label variable anc4 "At least 4 ANC visits (sens.)"

gen anc8 = (anc_n >= 8) if !missing(anc_n)
label variable anc8 "At least 8 ANC visits (MAIN, WHO 2016)"

clonevar anc_first_mo = m13
replace  anc_first_mo = . if inlist(m13, 98, 99)
label variable anc_first_mo "Month of pregnancy at first ANC (DK = missing)"

gen anc_early = .
replace anc_early = 1 if anc_first_mo <= 3
replace anc_early = 0 if anc_first_mo >  3 & !missing(anc_first_mo)
replace anc_early = 0 if anc_n == 0
label variable anc_early "First ANC in first trimester (<=3 months)"

gen anc8_early = (anc8 == 1 & anc_early == 1) if !missing(anc8, anc_early)
replace anc8_early = 0 if anc8 == 0
label variable anc8_early "8+ ANC visits and first visit <=3 months"

gen anc4_early = (anc4 == 1 & anc_early == 1) if !missing(anc4, anc_early)
replace anc4_early = 0 if anc4 == 0       // <4 visits fails regardless of timing
label variable anc4_early "4+ ANC visits and first visit <=3 months"

*==============================================================*
* 5. ANC QUALITY ITEMS (Cooper et al.)
*    DK -> missing ; no ANC -> 0
*    Weight (m42a) is NOT asked in Ethiopia DHS-8 -> excluded from main composite
*==============================================================*
capture program drop ancitem
program define ancitem
    args newvar oldvar
    gen `newvar' = `oldvar' if inlist(`oldvar', 0, 1)
    replace `newvar' = 0 if anc_n == 0
end

ancitem anc_q_wtgain  m42m
label variable anc_q_wtgain "ANC: weight gain monitored (DHS-8 substitute for weight)"

ancitem anc_q_bp      m42c
label variable anc_q_bp "ANC: blood pressure measured"

ancitem anc_q_urine   m42d
label variable anc_q_urine "ANC: urine sample taken"

ancitem anc_q_blood   m42e
label variable anc_q_blood "ANC: blood sample taken"

gen anc_q_iron = m45 if inlist(m45, 0, 1)
replace anc_q_iron = 0 if missing(m45) & anc_n == 0
label variable anc_q_iron "Iron tablets/syrup given or bought during pregnancy"

*--------------------------------------------------------------*
* Tetanus: main = protected at birth (DHS algorithm); alt = >=1 injection this pregnancy
* DHS convention: DK number of doses (8) counted as 0
*--------------------------------------------------------------*
gen tt_preg  = cond(inrange(m1, 1, 7),  m1,  0)
gen tt_prior = cond(inrange(m1a, 1, 7), m1a, 0)
gen tt_total = tt_preg + tt_prior

gen child_age_yr = (v008 - p3) / 12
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

*--------------------------------------------------------------*
* Composites: 1 if all items == 1 ; 0 if ANY item == 0 ; missing otherwise
*--------------------------------------------------------------*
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

* MAIN (harmonized with DHS-7): 5 items, no weight
allitems anc_q_all5,  items(anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt)
label variable anc_q_all5 "ANC quality: all 5 items (BP, urine, blood, iron, TT) - MAIN"

* DHS-8 sensitivity: + weight-gain monitoring
allitems anc_q_all6m, items(anc_q_wtgain anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt)
label variable anc_q_all6m "ANC quality: 6 items incl. weight-gain monitored (DHS-8 sens.)"

* item counts, for descriptives
egen anc_q_score5 = rowtotal(anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt), missing
label variable anc_q_score5 "Number of ANC quality items received (0-5)"

egen anc_q_score6 = rowtotal(anc_q_wtgain anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt), missing
label variable anc_q_score6 "Number of ANC quality items received (0-6, DHS-8)"

gen anc8_q5 = .
replace anc8_q5 = 1 if anc8 == 1 & anc_q_all5 == 1
replace anc8_q5 = 0 if anc8 == 0 | anc_q_all5 == 0
label variable anc8_q5 "8+ ANC visits AND all 5 quality items"


*==============================================================*
* 6. Labels and checks
*==============================================================*
label define yesno 0 "No" 1 "Yes", replace
label values twin anc1 anc4 anc_early anc4_early anc_q_wtgain anc_q_bp anc_q_urine ///
             anc_q_blood anc_q_iron anc_q_tt anc_q_tt_inj anc_q_all5 anc_q_all6m yesno

tab1 anc1 anc4 anc8 anc_early anc4_early anc8_early , m
tab1 anc_q_bp anc_q_urine anc_q_blood anc_q_iron anc_q_tt anc_q_all5 anc_q_all6m, m

assert anc_early  == 0 if anc_n == 0
assert anc4_early == 0 if anc4  == 0
assert anc_q_all5 == 0 if anc_n == 0
assert anc8_early == 0 if anc8 == 0
assert anc8 <= anc4 if !missing(anc8, anc4)

* twins: neonatal death is much higher - check the numbers
tab twin ndeath28, row m

* NEXT: delivery (m15), immediate newborn care / PNC (m19, m34, m70-m76),
*       cascade tiers, covariates, survey design


*==============================================================*
* 7. Delivery: contact and timing
*    Rule: DK (98) / missing (99) -> missing; no delivery -> 0 for dependent items
*==============================================================*

capture drop ins_del del_type
 
* Institutional delivery (home vs. any institution regardless of level, other = missing)
gen byte ins_del = .

replace ins_del = 0 if inlist(m15, 11, 12)       // Home
replace ins_del = 1 if inlist(m15, 21, 22, 23, 26, ///
                              31, 32, 36, 41, 46) // Institution
replace ins_del = . if m15 == 96                  // Other

label variable ins_del "Institutional delivery"

label define ins_del_lbl ///
    0 "Home delivery" ///
    1 "Institutional delivery", replace

label values ins_del ins_del_lbl

* Detailed delivery place
gen byte del_type = .

replace del_type = 0 if inlist(m15, 11, 12)       // Home
replace del_type = 1 if m15 == 21                 // Government hospital
replace del_type = 2 if inlist(m15, 22, 23, 26)   // Government primary facility
replace del_type = 3 if m15 == 31                 // Private hospital
replace del_type = 4 if inlist(m15, 32, 36)       // Private clinic/medical sector
replace del_type = 5 if inlist(m15, 41, 46)       // NGO facility
replace del_type = . if m15 == 96                 // Other

label variable del_type "Type of delivery place"

label define del_type_lbl ///
    0 "Home" ///
    1 "Government hospital" ///
    2 "Government health center/post" ///
    3 "Private hospital" ///
    4 "Private clinic/medical sector" ///
    5 "NGO facility", replace

label values del_type del_type_lbl

* level of delivery site 
capture drop del_level

gen byte del_level = .

replace del_level = 0 if del_type == 0              // Home
replace del_level = 1 if inlist(del_type, 2, 4, 5)     // Primary (including NGO: level unclear)
replace del_level = 2 if inlist(del_type, 1, 3)     // Secondary
 
label variable del_level "Level of delivery facility"

label define del_level_lbl ///
    0 "Home" ///
    1 "Primary-level facility" ///
    2 "Secondary-level facility", replace

label values del_level del_level_lbl



*--------------------------------------------------------------*
* Skilled birth attendance (regardless of place)
*   m3a doctor, m3b nurse, m3c midwife, m3d health officer
*   1 = any skilled attendant; 0 = all skilled items "no";
*   missing = no "yes" and at least one item DK/missing
*--------------------------------------------------------------*
gen byte sba = .
replace sba = 1 if m3a == 1 | m3b == 1 | m3c == 1 | m3d == 1
replace sba = 0 if missing(sba) & m3a == 0 & m3b == 0 & m3c == 0 & m3d == 0
label variable sba "Delivery assisted by skilled attendant (doctor/nurse/midwife/HO) - MAIN"

gen byte sba_strict = .
replace sba_strict = 1 if m3a == 1 | m3b == 1 | m3c == 1
replace sba_strict = 0 if missing(sba_strict) & m3a == 0 & m3b == 0 & m3c == 0
label variable sba_strict "Delivery assisted by doctor/nurse/midwife only (sens.)"

* Highest-level attendant (DHS convention: count only the most qualified)
gen byte del_attend = .
replace del_attend = 5 if m3n == 1                              // no one
replace del_attend = 4 if m3k == 1                              // other / relative
replace del_attend = 3 if m3g == 1                              // TBA
replace del_attend = 2 if m3e == 1                              // HEW
replace del_attend = 1 if sba == 1                              // skilled
label define del_attend_lbl 1 "Skilled (doctor/nurse/midwife/HO)" 2 "Health extension worker" ///
    3 "Traditional birth attendant" 4 "Other/relative" 5 "No one", replace
label values del_attend del_attend_lbl
label variable del_attend "Highest-level birth attendant"


label values sba sba_strict yesno
tab1 sba sba_strict del_attend, m

tab sba ins_del, row m                  // skilled attendance by place
count if sba == 1 & ins_del == 0        // skilled HOME births: report this number
count if sba == 0 & ins_del == 1        // facility births without skilled attendant: inspect
assert sba_strict <= sba if !missing(sba, sba_strict)


*==============================================================*
* 7. NEWBORN PNC: check, timing, provider, quality
*    Ethiopia DHS-8 NR file. Run AFTER sections 1-6 (sample, outcome, ANC).
*    Adapted from the India DHS-7 code (m70-m76, v426) + DHS-8 items
*    (m77a, m78a-e, mnb*). Child-level items -> do NOT copy across twins.
*==============================================================*

*--------------------------------------------------------------*
* 7.0 Remaining checks (run, read, then continue)
*--------------------------------------------------------------*
tab m71, nolabel                        //  100 = immediately/in first hr, 101 = 1 hour, 201 = 1 day, 301 = 1 week
tab m75, nolabel                        // 'zero hours' / 'one day' / 'dk' numeric codes
tab m4 if missing(m34), m               // is missing m34 = never breastfed (m4 == 94)?
tab m19a m19 if inlist(m19, 9996, 9998), m
tab m77 m77a, m

*--------------------------------------------------------------*
* 7.1 Time-code converter -> hours
*     000 = immediately ; 1xx = hours (100 = <1h, 101 = 1h ...)
*     2xx = days (201 = 1 day) ; 3xx = weeks (301 = 1 week)
*     x98/x99 and 998 = DK -> missing
*     NOT for m77a: it is already in hours (0 = immediately, 24 = 24+)
*--------------------------------------------------------------*
capture program drop to_hours
program define to_hours
    args newvar oldvar
    gen `newvar' = .
    replace `newvar' = 0                       if `oldvar' == 0
    replace `newvar' = `oldvar' - 100          if inrange(`oldvar', 100, 197)
    replace `newvar' = (`oldvar' - 200) * 24   if inrange(`oldvar', 200, 298)
    replace `newvar' = (`oldvar' - 300) * 168  if inrange(`oldvar', 300, 398)
end

to_hours h_m71 m71          // check after discharge / home delivery
to_hours h_m75 m75          // check before discharge (facility)

* Did a check happen on the relevant path?
gen     pnc_check = .
replace pnc_check = (m74 == 1) if ins_del == 1 & !missing(m74)
replace pnc_check = 1          if ins_del == 1 & m74 == 0 & m70 == 1
replace pnc_check = (m70 == 1) if ins_del == 0 & !missing(m70)
label variable pnc_check "Newborn check received (facility: before discharge, or after if none before; home: after delivery)"

* Hours to that check, only when the check happened
gen     pnc_hrs = .
replace pnc_hrs = h_m75 if ins_del == 1 & m74 == 1              // facility: before discharge
replace pnc_hrs = h_m71 if ins_del == 1 & m74 == 0 & m70 == 1   // facility: no pre-discharge check, check after
replace pnc_hrs = h_m71 if ins_del == 0 & m70 == 1              // home
label variable pnc_hrs "Hours from birth to first newborn check (no check / DK = missing)"

* Sanity checks
tab ins_del pnc_check, m
tab pnc_check if !missing(pnc_hrs)        // should all be 1
summ pnc_hrs, detail
tab m75 if ins_del == 1 & m74 == 1 & missing(pnc_hrs)   // leftover = DK codes only
tab m71 if ins_del == 0 & m70 == 1 & missing(pnc_hrs)

*--------------------------------------------------------------*
* 7.2 Any newborn check
*     m70 (after discharge / home) is asked of everyone. 
*     m74 (before discharge) is asked only of facility births.
*     => 'no check' requires m70 = no AND (m74 = no OR a home birth).
*     Facility births with m74 missing and m70 = no stay MISSING
*     (we do not know whether a pre-discharge check happened).
*--------------------------------------------------------------*
gen pnc_any = .
replace pnc_any = 1 if m70 == 1 | m74 == 1
replace pnc_any = 0 if missing(pnc_any) & m70 == 0 ///
                     & (m74 == 0 | (missing(m74) & ins_del == 0))
label variable pnc_any "Newborn received any postnatal check (ever)"

count if m70 == 0 & missing(m74) & ins_del == 1     // report: facility births, pre-discharge status unknown

*--------------------------------------------------------------*
* 7.3 Timing. 1 = first check within window ; 0 = no check or later ;
*     missing = check reported but time unknown (DK)
*--------------------------------------------------------------*
capture program drop pnctime
program define pnctime
    args newvar maxh
    gen `newvar' = .
    replace `newvar' = 1 if pnc_any == 1 & pnc_hrs <= `maxh' & !missing(pnc_hrs)
    replace `newvar' = 0 if pnc_any == 1 & pnc_hrs >  `maxh' & !missing(pnc_hrs)
    replace `newvar' = 0 if pnc_any == 0
end

pnctime pnc_1h         1     // MAIN: codes 000/100 and 101 ("hours: 1") count as within 1 hour
pnctime pnc_24h        24
pnctime pnc_2d         48
pnctime pnc_28d        671   // days 0-27 (matches NMR); checks at 28+ days (e.g. 245 = 45 days) count as late
label variable pnc_1h        "First newborn check within 1 hour (<=1h)"
label variable pnc_24h       "First newborn check within 24 hours"
label variable pnc_2d        "First newborn check within 2 days"
label variable pnc_28d       "First newborn check within 28 days (day 0-27)"

//count if pnc_any == 1 & missing(pnc_hrs)  : 76 obs PNC timing DK

*--------------------------------------------------------------*
* 7.5 Immediate newborn care items
*--------------------------------------------------------------*

* (a) birth weight measured. m19a: 0 not weighed, 1 card, 2 recall, 8 DK (~10% of births!)
gen bw_measured = .
replace bw_measured = 1 if inlist(m19a, 1, 2)
replace bw_measured = 0 if m19a == 0
label variable bw_measured "Birth weight measured (card or recall; DK = missing)"
* NOTE: DHS does not time-stamp the weighing -> 'immediately after birth' cannot be verified

* (b) early breastfeeding. m34: 0 = immediately, 1xx hours, 2xx days
to_hours bf_hrs m34
gen bf_early        = (bf_hrs <= 1)  if !missing(bf_hrs)
replace bf_early        = 0 if missing(bf_hrs) & m4 == 94     // never breastfed (VERIFY with 7.0 check)
label variable bf_early        "Breastfeeding started within 1 hour (<=1h)"
 
* (d) Skin-to-skin contact (SSC)
*     M77: 0 no ; 1 on chest, bare skin ; 2 on chest, not bare skin ;
*          3 on chest, DK bare skin ; 8 DK
*     M77a: hours after birth (0 = immediately, 24 = 24+ hours);
*           already in hours - do NOT run to_hours on it
*--------------------------------------------------------------*
tab m77a, m nolabel            // confirm no DK code (98) hiding behind labels

* Any SSC (bare skin)
gen     ssc_any = .
replace ssc_any = 1 if m77 == 1
replace ssc_any = 0 if inlist(m77, 0, 2)          // no contact, or on chest but not bare skin
label variable ssc_any "Skin-to-skin contact (bare skin) after birth"
*   m77 == 3 (bare skin DK) and 8 (DK) -> missing

* Within 1 hour. 1 = SSC within window ; 0 = no SSC or later ;
* missing = SSC reported but timing DK
gen     ssc_1h = .
replace ssc_1h = 1 if ssc_any == 1 & inrange(m77a, 0, 1)
replace ssc_1h = 0 if ssc_any == 1 & m77a > 1 & !missing(m77a)
replace ssc_1h = 0 if ssc_any == 0
label variable ssc_1h "Skin-to-skin within 1 hour of birth (<=1h)"

*--------------------------------------------------------------*
* 7.4 Provider of the FIRST check
*     M72/M76: 11 doctor, 12 nurse/midwife, 13 auxiliary midwife,
*              14 health officer, 15 health extension worker,
*              21 TBA, 96 other.  (20 and 10 are header codes)
*--------------------------------------------------------------*
local prof_codes "11, 12, 13, 14"       // edit if you want to drop auxiliary midwife (13) as a sensitivity

gen prof71 = inlist(m72, `prof_codes') if !missing(m72) & !inlist(m72, 98, 99)
gen prof76 = inlist(m76, `prof_codes') if !missing(m76) & !inlist(m76, 98, 99)

gen     first_prof = .
replace first_prof = prof76 if ins_del == 1 & m74 == 1
replace first_prof = prof71 if ins_del == 1 & m74 == 0 & m70 == 1
replace first_prof = prof71 if ins_del == 0 & m70 == 1

gen pnc_prof_any = .
replace pnc_prof_any = 0 if pnc_any == 1 & missing(pnc_prof_any) ///
    & (m70 != 1 | prof71 == 0) ///            after-discharge/home check absent or non-prof
    & (m74 != 1 | prof76 == 0) ///            pre-discharge check absent or non-prof
    & !(ins_del == 1 & missing(m74))          // pre-discharge status unknown -> stay missing

replace pnc_prof_any = 1 if (m70 == 1 & prof71 == 1) | (m74 == 1 & prof76 == 1)
label variable pnc_prof_any "Any newborn check by doctor/nurse/midwife/HO"
label variable first_prof   "First newborn check by doctor/nurse/midwife/HO"

* Timely AND professional first check (the check within 1h must be the professional one)
*   1 = first check <=1h by professional
*   0 = no check, check >1h, or first check by non-professional
*   . = check within 1h but provider unknown, or timing DK with professional provider
gen byte pnc_1h_prof = .
replace pnc_1h_prof = 1 if pnc_1h == 1 & first_prof == 1
replace pnc_1h_prof = 0 if pnc_1h == 0 | first_prof == 0
label variable pnc_1h_prof "First newborn check within 1h by doctor/nurse/midwife/HO"
	
	
/* (d) cord care and bathing (VERIFY mnb codes with tab1 mnb6 mnb10, m)
gen cord_chx = (mnb10 == 1) if inlist(mnb10, 0, 1)
label variable cord_chx "Chlorhexidine applied to cord"

gen cord_harm = .
replace cord_harm = 0 if mnb6 == 0 | mnb6 == 1
replace cord_harm = 1 if mnb6 == 1 & (mnb7d == 1 | mnb7e == 1 | mnb7f == 1 | mnb7g == 1 | mnb7h == 1)
label variable cord_harm "Harmful substance on cord (ash, dung, oil, butter, ointment)"

to_hours bath_hrs mnb1
gen bath_delayed = (bath_hrs >= 24) if !missing(bath_hrs)
label variable bath_delayed "First bath >= 24 hours after birth" */

/*--------------------------------------------------------------*
* 7.6 Content of the check in the first 2 days (m78a-e = newborn items)
*     m78f-h are MATERNAL items -> excluded.
*--------------------------------------------------------------*
tab m78a pnc_any, m                      // are these asked of babies with no check? decides 'no check -> 0'

capture program drop pncitem
program define pncitem
    args newvar oldvar
    gen `newvar' = `oldvar' if inlist(`oldvar', 0, 1)
    replace `newvar' = 0 if pnc_any == 0
end

pncitem nb_cord      m78a
pncitem nb_temp      m78b
pncitem nb_danger    m78c
pncitem nb_bfcounsel m78d
pncitem nb_bfobserve m78e
label variable nb_cord      "2-day check: cord examined"
label variable nb_temp      "2-day check: temperature measured"
label variable nb_danger    "2-day check: danger signs assessed"
label variable nb_bfcounsel "2-day check: breastfeeding counselling"
label variable nb_bfobserve "2-day check: breastfeeding observed"

allitems nb_all5, items(nb_cord nb_temp nb_danger nb_bfcounsel nb_bfobserve)
label variable nb_all5 "All 5 newborn content items in first 2 days"
egen nb_score5 = rowtotal(nb_cord nb_temp nb_danger nb_bfcounsel nb_bfobserve), missing
label variable nb_score5 "Newborn content items received (0-5)" */

*==============================================================*
* 8. PERINATAL CARE CASCADE
*    Rule (same as allitems): 1 if ALL components == 1
*                             0 if ANY component == 0
*                             . otherwise (no 0, at least one missing)
*==============================================================*

* components must be strictly 0/1/. before combining
foreach v in anc1 anc4 anc8 ins_del pnc_1h pnc_1h_prof anc_q_all5 anc_q_all6m ///
             bw_measured bf_early ssc_1h pnc_prof_any pnc_1h_prof {
    capture assert inlist(`v', 0, 1, .)
    if _rc display as error "`v' has values other than 0/1/. - fix before continuing"
}

*--------------------------------------------------------------*
* 8.1 Binary (cumulative) stage indicators - MAIN, per analysis plan table
*--------------------------------------------------------------*
* Stage 1: Service contact = ANC 1+ & institutional delivery
allitems c_contact, items(anc1 ins_del)
label variable c_contact "Cascade 1: Service contact (ANC1+ & facility delivery)"

* Stage 2: Crude coverage = ANC 8+ & institutional delivery & newborn check <=1h
allitems c_crude, items(anc8 ins_del pnc_1h)
label variable c_crude "Cascade 2: Crude coverage (ANC4+ & facility & PNC<=1h)"

* Stage 3: Effective coverage
*   ANC 48 with all quality items  (anc8, anc_q_all5)
*   institutional delivery         (ins_del)
*   newborn check <=1h by SBA      (pnc_1h_prof)
*   weighed at birth               (bw_measured)
*   breastfed <=1h                 (bf_early)
*   skin-to-skin <=1h              (ssc_1h)
allitems c_effect, items(anc8 anc_q_all5 ins_del pnc_1h_prof bw_measured bf_early ssc_1h)
label variable c_effect "Cascade 3: Effective coverage (quality-adjusted)"

*--------------------------------------------------------------*
* 8.2 Nesting checks: effective is a subset of crude is a subset of contact
*     (holds for the ANC4 versions; c_effect is NOT nested in c_crude8)
*--------------------------------------------------------------*
assert c_crude  <= c_contact if !missing(c_crude, c_contact)
assert c_effect <= c_crude   if !missing(c_effect, c_crude)
 
*--------------------------------------------------------------*
* 8.4 Mutually exclusive stage (highest stage reached)
*     0 = no contact
*     1 = contact, not crude
*     2 = crude, not effective
*     3 = effective
*     . = stage cannot be determined (e.g. crude==1 but effective missing)
*--------------------------------------------------------------*
gen byte c_stage = .
replace c_stage = 0 if c_contact == 0
replace c_stage = 1 if c_contact == 1 & c_crude  == 0
replace c_stage = 2 if c_crude   == 1 & c_effect == 0
replace c_stage = 3 if c_effect  == 1
label define c_stage_lbl 0 "No contact" 1 "Contact only" ///
                         2 "Crude, not effective" 3 "Effective", replace
label values c_stage c_stage_lbl
label variable c_stage "Highest cascade stage reached (mutually exclusive)"

* consistency with the binaries
assert c_contact == 0 if c_stage == 0
assert c_contact == 1 & c_crude == 0 if c_stage == 1
assert c_crude == 1 & c_effect == 0  if c_stage == 2
assert c_effect == 1 if c_stage == 3

*==============================================================*
* 9. Descriptives and missingness diagnostics
*==============================================================*
tab1 c_contact c_crude c_effect    , m
tab c_stage, m

* where does missingness in each stage come from?
display as text _n "--- missing components among those otherwise eligible ---"
foreach v in anc1 ins_del {
    quietly count if missing(c_contact) & missing(`v')
    display as text "contact missing due to `v': " r(N)
}
foreach v in anc4 ins_del pnc_1h {
    quietly count if missing(c_crude) & missing(`v')
    display as text "crude missing due to `v': " r(N)
}
foreach v in anc4 anc_q_all5 ins_del pnc_1h_prof bw_measured bf_early ssc_1h {
    quietly count if c_crude == 1 & missing(c_effect) & missing(`v')
    display as text "effective missing (among crude==1) due to `v': " r(N)
}

* raw gradient with the outcome (unweighted, for a first look)
tab c_stage ndeath_d1_27, row m
tab c_contact ndeath_d1_27, row
tab c_crude   ndeath_d1_27, row
tab c_effect  ndeath_d1_27, row
