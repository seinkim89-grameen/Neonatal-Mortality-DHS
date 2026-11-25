*==============================================================*
* 00_master_dhs8.do  -  run the NR pipeline for all DHS-8 countries
*==============================================================*
clear all
set more off
set maxvar 30000

global data "M:/개인자료/data/"
global code "M:/개인자료/code/"          // <- folder where 01_ and 02_ do-files are saved
global out  "$data/clean_dhs8"
capture mkdir "$out"

do "$code/01_programs_dhs8.do"

*--------------------------------------------------------------*
* Countries (DHS country codes)
*   AO Angola 2023-24      BD Bangladesh 2022     BF Burkina Faso 2021
*   KH Cambodia 2021-22    CD DR Congo 2023-24    CI Cote d'Ivoire 2021
*   GH Ghana 2022          JO Jordan 2023         KE Kenya 2022
*   LS Lesotho 2023-24     MW Malawi 2024         ML Mali 2023-24
*   MZ Mozambique 2022-23  NP Nepal 2022          NG Nigeria 2024
*   PH Philippines 2022    SN Senegal 2023        TJ Tajikistan 2023
*   TZ Tanzania 2022       ZM Zambia 2024         ET Ethiopia 2024-25
*      Guninea 2023-2024 
*--------------------------------------------------------------*
local countries ET AO BD BF KH CD CI GH JO KE LS MW ML MZ NP NG PH SN TJ TZ ZM

* Optional: fix a path by hand if the automatic search picks the wrong file
global nr_ET "$data/Ethiopia2425/ETNR8ADT/ETNR8AFL.dta"
* global nr_KE "$data/Kenya2022/KENR8CDT/KENR8CFL.dta"

* Optional: provider codes (m72/m76) to treat as NON-professional, per country
* global profx_ET "13"       // e.g. drop auxiliary midwife in a sensitivity run

*--------------------------------------------------------------*
* Loop
*--------------------------------------------------------------*
local done ""
local failed ""
foreach cc of local countries {
    if "${nr_`cc'}" != "" local f "${nr_`cc'}"
    else {
        findnr `cc'
        local f "`r(file)'"
    }
    if "`f'" == "" {
        display as error "`cc': NR file not found under $data"
        local failed `failed' `cc'
        continue
    }
    capture log close c_log
    log using "$out/log_`cc'.smcl", replace name(c_log)
    capture noisily do "$code/02_prep_nr_dhs8.do" `cc' "`f'"
    local rc = _rc
    log close c_log
    if `rc' local failed `failed' `cc'
    else    local done   `done' `cc'
}
display as result _n "Done:   `done'"
display as error      "Failed: `failed'   (open $out/log_CC.smcl)"

*--------------------------------------------------------------*
* Append and survey design
*--------------------------------------------------------------*
clear
foreach cc of local done {
    append using "$out/`cc'_nr8_clean.dta"
}
encode country, gen(country_id)

* strata and PSU numbers repeat across countries -> make them unique
egen strata_p = group(country v022)
egen psu_p    = group(country v021)
gen  wt       = v005 / 1000000          // within-country normalized weight

svyset psu_p [pw = wt], strata(strata_p) singleunit(centered)

save "$out/pooled_nr8_clean.dta", replace

* overview
tab country c_stage, row m
table country, statistic(mean ndeath_d1_27 c_contact c_crude c_effect) nformat(%5.3f)
