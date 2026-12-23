/*==============================================================================
  01_import_clean.do
  Import the merged Overton sample (paper-level, sheet "Merged sample") and
  do basic cleaning: short variable names, Yes/No -> 0/1, labelled categoricals,
  dates, ID checks and internal consistency checks.

  Input : release/overton_sample_merged_v0.2.xlsx   (sheet "Merged sample")
  Output: analysis/output/overton_sample_clean.dta
          analysis/output/01_import_clean.log

  Paths are relative to the data folder. Set $overton_data before running
  if your copy lives elsewhere.
==============================================================================*/

version 17
clear all
set more off

if "$overton_data" == "" global overton_data "C:/Users/u2272618/GitHub/RTW-Overton-Analysis/data"
cd "$overton_data"

capture mkdir "analysis/output"
capture log close
log using "analysis/output/01_import_clean.log", replace text

local csv "release/papers_coded_cited.csv"
import delimited `csv', varnames(1) clear


***CLEANING --------------------------------------------------------------------

label define truefalse 0 "FALSE" 1 "TRUE"

ds

foreach v in `r(varlist)' {
    cap assert inlist(`v', "TRUE", "FALSE", "")
	if _rc == 0 {
		local lab : variable label `v'
		gen byte temp = cond(`v' == "TRUE", 1, cond(`v' == "FALSE", 0, .))
		order temp, after(`v')
		drop `v'
		rename temp `v'
		label variable `v' `"`lab'"'
		label values `v' truefalse
	}
}

encode journal_key, gen(journal_id)

* Short journal names for tables/figures (codes unchanged; aea_pp stays the base)
local nm_aea_pp      "AEA P&P"
local nm_aej_applied "AEJ: Applied"
local nm_aej_macro   "AEJ: Macro"
local nm_aer         "AER"
local nm_arecon      "Annual Rev. Econ."
local nm_ecta        "Econometrica"
local nm_jae         "J. Account. Econ."
local nm_jeea        "JEEA"
local nm_jel         "JEL"
local nm_jep         "JEP"
local nm_jf          "J. Finance"
local nm_jfe         "JFE"
local nm_jme         "J. Monetary Econ."
local nm_joe         "J. Econometrics"
local nm_jole        "J. Labor Econ."
local nm_jpe         "JPE"
local nm_qje         "QJE"
local nm_restat      "REStat"
local nm_restud      "REStud"
local nm_rfs         "RFS"
qui levelsof journal_id, local(jlevels)
foreach l of local jlevels {
	local k : label journal_id `l'
	if `"`nm_`k''"' != "" label define journal_id `l' `"`nm_`k''"', modify
}
encode primary_topic, gen(primary_topic_id)

foreach v in policy_cites policy_cites_government policy_cites_igo policy_cites_legislative policy_cites_think_tank_ngo cited_by_count abs_flesch_reading_ease {
	qui sum `v'
	gen `v'_std = (`v' - `r(mean)')/`r(sd)'
	gen ln_`v' = ln(`v')
}


*** REGRESSIONS  ---------------------------------------------------------------

reg policy_cites i.journal_id is_oa cited_by_count fwci abs_flesch_reading_ease i.publication_year, r

reghdfe policy_cites i.journal_id is_oa cited_by_count fwci abs_flesch_reading_ease_std, vce(robust) absorb(publication_year primary_topic_id)
estimates store m_all

foreach v in  government igo legislative think_tank_ngo {
	*reg policy_cites_`v' i.journal_id is_oa cited_by_count fwci abs_flesch_reading_ease, r
	reghdfe policy_cites_`v' i.journal_id is_oa cited_by_count fwci abs_flesch_reading_ease_std, vce(robust) absorb(publication_year primary_topic_id)
	estimates store m_`v'
}


*** COEFPLOTS: journal effects (sorted) + reading ease ------------------------
* One figure per outcome: journal FEs sorted highest to lowest (relative to the
* base journal, AEA P&P, plotted at 0), then the coefficient on standardised
* Flesch reading ease from the same regression. 95% CIs, robust SEs.
* Requires coefplot:  ssc install coefplot

capture which coefplot
if _rc ssc install coefplot, replace
capture mkdir "analysis/output/figures"

* Returns r(order): journal coefficient names from the active estimates,
* sorted by point estimate, highest first (names exactly as in e(b)).
capture program drop journal_order
program define journal_order, rclass
	tempname b M
	matrix `b' = e(b)
	local names : colnames `b'
	local jn
	local j 0
	forvalues k = 1/`=colsof(`b')' {
		local nm : word `k' of `names'
		if strpos("`nm'", ".journal_id") {
			local ++j
			local jn `jn' `nm'
			matrix `M' = nullmat(`M') \ (`j', `b'[1, `k'])
		}
	}
	mata: st_local("idx", invtokens(strofreal(sort(st_matrix("`M'"), -2)[., 1]')))
	local out
	foreach i of local idx {
		local out `out' `: word `i' of `jn''
	}
	return local order `out'
end

local t_all            "All policy citations"
local t_government     "Government"
local t_igo            "Intergovernmental orgs (IGO)"
local t_legislative    "Legislative"
local t_think_tank_ngo "Think tank / NGO"

local panels
foreach m in all government igo legislative think_tank_ngo {
	estimates restore m_`m'
	journal_order
	local ord `r(order)'
	local top : word 1 of `ord'

	coefplot m_`m', ///
		keep(*.journal_id abs_flesch_reading_ease_std) ///
		order(`ord' abs_flesch_reading_ease_std) ///
		baselevels ///
		coeflabels(abs_flesch_reading_ease_std = "Flesch reading ease (+1 SD)") ///
		headings(`top' = "{bf:Journal (vs. AEA P&P)}" ///
		         abs_flesch_reading_ease_std = "{bf:Abstract readability}") ///
		xline(0, lcolor(gs10) lpattern(dash)) ///
		msymbol(D) msize(small) mcolor(navy) ///
		ciopts(recast(rcap) lcolor(navy%60)) levels(95) ///
		title("`t_`m''", size(medium)) ///
		xtitle("Effect on policy citations (count)") ///
		ylabel(, labsize(small)) grid(none) ///
		graphregion(color(white)) plotregion(color(white)) ///
		name(cp_`m', replace)
	graph export "analysis/output/figures/coefplot_journal_`m'.png", replace width(2000)
	local panels `panels' cp_`m'
}

* All five outcomes side by side (each panel sorted by its own estimates)
graph combine `panels', cols(5) xsize(20) ysize(8) iscale(*0.9) ///
	note("Each panel: reghdfe with year and primary-topic FEs; controls: open access, total citations, FWCI. Robust 95% CIs.", size(vsmall)) ///
	graphregion(color(white)) name(cp_combined, replace)
graph export "analysis/output/figures/coefplot_journal_combined.png", replace width(4000)

* All five outcomes in one plot, journals sorted by the effect on total cites
estimates restore m_all
journal_order
local ord_all `r(order)'
local top_all : word 1 of `ord_all'

coefplot ///
	(m_all,            label("All")          mcolor(black)      ciopts(lcolor(black%60))) ///
	(m_government,     label("Government")   mcolor(navy)       ciopts(lcolor(navy%60))) ///
	(m_igo,            label("IGO")          mcolor(dkorange)   ciopts(lcolor(dkorange%60))) ///
	(m_legislative,    label("Legislative")  mcolor(forest_green) ciopts(lcolor(forest_green%60))) ///
	(m_think_tank_ngo, label("Think tank / NGO") mcolor(cranberry) ciopts(lcolor(cranberry%60))), ///
	keep(*.journal_id abs_flesch_reading_ease_std) ///
	order(`ord_all' abs_flesch_reading_ease_std) ///
	baselevels ///
	coeflabels(abs_flesch_reading_ease_std = "Flesch reading ease (+1 SD)") ///
	headings(`top_all' = "{bf:Journal (vs. AEA P&P)}" ///
	         abs_flesch_reading_ease_std = "{bf:Abstract readability}") ///
	xline(0, lcolor(gs10) lpattern(dash)) ///
	msymbol(D) msize(vsmall) ciopts(recast(rcap)) levels(95) ///
	xtitle("Effect on policy citations (count)") ///
	ylabel(, labsize(small)) grid(none) ///
	legend(rows(1) position(6) size(small)) ///
	note("Journals sorted by effect on all policy citations. reghdfe with year and primary-topic FEs;" ///
	     "controls: open access, total citations, FWCI. Robust 95% CIs.", size(vsmall)) ///
	xsize(7) ysize(9) ///
	graphregion(color(white)) plotregion(color(white)) ///
	name(cp_overlay, replace)
graph export "analysis/output/figures/coefplot_journal_overlay.png", replace width(2400)

preserve
gen one = 1
collapse (count) n=one (mean) policy_cites, by(primary_topic)

