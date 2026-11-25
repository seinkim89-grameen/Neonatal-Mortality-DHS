*==============================================================*
* 01_programs_dhs8.do  -  helper programs (run once from master)
*==============================================================*

*--------------------------------------------------------------*
* findnr CC : searches $data (up to 2 folder levels deep) for CCNR8*FL.dta
*             returns r(file) = full path ("" if not found)
*--------------------------------------------------------------*
capture program drop findnr
program define findnr, rclass
    args cc
    local hit ""
    local n 0
    local f0 : dir "$data" files "`cc'NR8*FL.dta"
    foreach f of local f0 {
        local hit "$data/`f'"
        local ++n
    }
    local d1list : dir "$data" dirs "*"
    foreach d1 of local d1list {
        local f1 : dir "$data/`d1'" files "`cc'NR8*FL.dta"
        foreach f of local f1 {
            local hit "$data/`d1'/`f'"
            local ++n
        }
        local d2list : dir "$data/`d1'" dirs "*"
        foreach d2 of local d2list {
            local f2 : dir "$data/`d1'/`d2'" files "`cc'NR8*FL.dta"
            foreach f of local f2 {
                local hit "$data/`d1'/`d2'/`f'"
                local ++n
            }
        }
    }
    if `n' > 1 display as error "`cc': `n' NR8 files found - using `hit' (set global nr_`cc' to override)"
    return local file "`hit'"
end

*--------------------------------------------------------------*
* ancitem new old : 0/1 kept, DK -> missing, no ANC -> 0
*--------------------------------------------------------------*
capture program drop ancitem
program define ancitem
    args newvar oldvar
    gen `newvar' = `oldvar' if inlist(`oldvar', 0, 1)
    replace `newvar' = 0 if anc_n == 0
end

*--------------------------------------------------------------*
* allitems new, items() : 1 if all ==1 ; 0 if any ==0 ; . otherwise
*--------------------------------------------------------------*
capture program drop allitems
program define allitems
    syntax newvarname, items(varlist)
    tempvar mn nmiss
    egen `mn'    = rowmin(`items')
    egen `nmiss' = rowmiss(`items')
    gen byte `varlist' = .
    replace `varlist' = 1 if `mn' == 1 & `nmiss' == 0
    replace `varlist' = 0 if `mn' == 0
end

*--------------------------------------------------------------*
* to_hours new old : DHS time codes -> hours
*   000 immediately ; 1xx hours ; 2xx days ; 3xx weeks ; x98/x99 -> missing
*--------------------------------------------------------------*
capture program drop to_hours
program define to_hours
    args newvar oldvar
    gen `newvar' = .
    replace `newvar' = 0                       if `oldvar' == 0
    replace `newvar' = `oldvar' - 100          if inrange(`oldvar', 100, 197)
    replace `newvar' = (`oldvar' - 200) * 24   if inrange(`oldvar', 200, 297)
    replace `newvar' = (`oldvar' - 300) * 168  if inrange(`oldvar', 300, 397)
end

*--------------------------------------------------------------*
* pnctime new maxhours : first newborn check within window
*--------------------------------------------------------------*
capture program drop pnctime
program define pnctime
    args newvar maxh
    gen byte `newvar' = .
    replace `newvar' = 1 if pnc_any == 1 & pnc_hrs <= `maxh' & !missing(pnc_hrs)
    replace `newvar' = 0 if pnc_any == 1 & pnc_hrs >  `maxh' & !missing(pnc_hrs)
    replace `newvar' = 0 if pnc_any == 0
end
