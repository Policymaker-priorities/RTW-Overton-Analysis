/*==============================================================================
  01_build_master.do
  Build the master paper-level dataset: one row per paper (16,147 papers,
  20 economics journals, 2016-2025).

  Inputs (release/):
    papers_coded_cited.csv      OpenAlex data + LLM coding + Overton policy
                                citations. Its citation counts are treated as
                                authoritative.
    authorships_stage1.csv      one row per author x institution (OpenAlex)
    overton_doi_sample_100.txt  DOIs of the 100-paper coded sample

  Output:
    analysis/output/overton_master.dta
    analysis/output/01_build_master.log

  Notes
  - Author names are in author order. Institutions and countries are listed
    once each, in order of first appearance. 583 papers have no authors in
    OpenAlex, so their author fields are blank.
  - The LLM coding (llm_* variables) only covers the papers coded so far
    (195 coded, 161 from the abstract). Everything else is missing.
  - Policy-citation variables are missing for the 38 papers with no DOI
    (these could not be queried in Overton). Citations are counted at four
    nested tiers (policy_cites_t1 ... t4 = policy_cites): see DATA_DICTIONARY.md.
  - Don't open and re-save the release CSVs in Excel: it rewrites dates and
    TRUE/FALSE values. (This file accepts both formats, but other code may not.)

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
log using "analysis/output/01_build_master.log", replace text

local papers  "release/papers_coded_cited.csv"
local authors "release/authorships_stage1.csv"
local s100    "release/overton_doi_sample_100.txt"


*==============================================================================
* 1. Authors: collapse author x institution rows to one row per paper
*==============================================================================
import delimited using "`authors'", varnames(1) bindquote(strict)            ///
    maxquotedrows(unlimited) encoding("utf-8") stringcols(_all) clear

keep openalex_id author_order author_name institution_name institution_country
destring author_order, replace
gen long row = _n

foreach v in author_name institution_name institution_country {
    replace `v' = strtrim(stritrim(`v'))
}

* First row for each author; first appearance of each institution / country
* within a paper (in author order)
bysort openalex_id author_order (row): gen byte new_name = _n == 1
bysort openalex_id institution_name (author_order row):                       ///
    gen byte new_inst = _n == 1 & institution_name != ""
bysort openalex_id institution_country (author_order row):                    ///
    gen byte new_ctry = _n == 1 & institution_country != ""

* Running "; "-separated lists within each paper; the last row holds the full list
sort openalex_id author_order row
foreach trio in "author_names author_name new_name"                          ///
                "author_insts institution_name new_inst"                     ///
                "author_countries institution_country new_ctry" {
    tokenize `trio'
    gen `1' = ""
    by openalex_id: replace `1' = `1'[_n-1]                                   ///
        + cond(`3', cond(`1'[_n-1] == "", "", "; ") + `2', "")
}

by openalex_id: keep if _n == _N
keep openalex_id author_names author_insts author_countries
label variable author_names     "Author names (author order)"
label variable author_insts     "Author institutions (distinct, order of appearance)"
label variable author_countries "Author countries (distinct, order of appearance)"
isid openalex_id

tempfile authors_paper
save `authors_paper'


*==============================================================================
* 2. 100-paper coded sample: list of DOIs
*==============================================================================
import delimited using "`s100'", varnames(nonames) stringcols(_all) clear
rename v1 doi
replace doi = lower(strtrim(doi))
drop if doi == ""
isid doi
assert _N == 100

tempfile sample100
save `sample100'


*==============================================================================
* 3. Papers
*==============================================================================
import delimited using "`papers'", varnames(1) bindquote(strict)             ///
    maxquotedrows(unlimited) encoding("utf-8") clear

assert _N == 16147
isid openalex_id

* Stata names are limited to 32 characters. import delimited either truncates
* longer headers or renames them v# (keeping the header as the label), so
* handle both.
foreach pair in "llm_cat_predicts_effects_with_models llm_cat_predicts_effects" ///
                "llm_cat_impacts_on_specific_groups llm_cat_specific_groups"    ///
                "multidisciplinary_beyond_econ_business multidisc_beyond_econ"  ///
                "policy_cites_government_legislature policy_cites_gov_leg_jud" {
    tokenize `pair'
    local tr = substr("`1'", 1, 32)
    capture confirm variable `tr', exact
    if !_rc {
        rename `tr' `2'
    }
    else {
        ds, has(varlabel "`1'")
        assert `: word count `r(varlist)'' == 1
        rename `r(varlist)' `2'
    }
    label variable `2' "`1'"
}

* Tidy strings
ds, has(type string)
foreach v in `r(varlist)' {
    replace `v' = strtrim(`v')
}
replace doi = lower(doi)


*------------------------------------------------------------------------------
* 3a. Merge authors and sample flag
*------------------------------------------------------------------------------
merge 1:1 openalex_id using `authors_paper', gen(_m_auth)
assert _m_auth != 2                      // every author row belongs to a paper
assert n_authors == 0 if _m_auth == 1    // unmatched = no authors in OpenAlex
drop _m_auth
order author_names author_insts author_countries, after(n_countries)

merge m:1 doi using `sample100', keep(master match) gen(_m_s100)
gen byte in_sample100 = _m_s100 == 3
drop _m_s100
assert in_sample100 == 0 if doi == ""
count if in_sample100
assert r(N) == 100
label variable in_sample100 "In the 100-paper coded sample (v0.2)"
order in_sample100, after(journal_key)


*------------------------------------------------------------------------------
* 3b. True/False -> 0/1 (blank -> missing). The pipeline writes True/False;
*     a copy re-saved in Excel has TRUE/FALSE, so compare in upper case.
*------------------------------------------------------------------------------
label define yesno 0 "No" 1 "Yes"

local tf is_paratext is_retracted has_abstract abstract_mentions_jel is_oa   ///
    in_top15_economics_only in_top15_all_fields has_usable_abstract          ///
    abstract_suspect_long                                                    ///
    llm_cat_proposes_novel_policy llm_cat_causal_effect_of_policy            ///
    llm_cat_descriptive_fact llm_cat_unintended_consequences                 ///
    llm_cat_predicts_effects llm_cat_cost_benefit_or_welfare                 ///
    llm_cat_identifies_mechanisms llm_cat_specific_groups                    ///
    llm_is_review llm_is_empirical llm_causal_design llm_policy_evaluation   ///
    multidisciplinary multidisc_beyond_econ any_author_outside_econ_business ///
    llm_jel_overlaps_author llm_jel_primary_major_in_author                  ///
    overton_queried policy_cited_any                                         ///
    policy_cited_t1 policy_cited_t2 policy_cited_t3 policy_cited_t4

foreach v of local tf {
    capture confirm string variable `v'
    if _rc {                              // imported as numeric: all blank
        assert missing(`v')
        continue
    }
    assert inlist(upper(`v'), "TRUE", "FALSE", "")
    local lab : variable label `v'
    gen byte temp = cond(upper(`v') == "TRUE", 1, cond(upper(`v') == "FALSE", 0, .))
    order temp, after(`v')
    drop `v'
    rename temp `v'
    if `"`lab'"' != "" label variable `v' `"`lab'"'
    label values `v' yesno
}


*------------------------------------------------------------------------------
* 3c. Coded categoricals -> labelled numerics
*     noextend: errors if a value appears that is not in the codebook
*------------------------------------------------------------------------------
label define llm_item_type 1 "research_article" 2 "review_article" 3 "non_research"
label define llm_research_type 1 "empirical" 2 "theory_and_empirical"        ///
    3 "theoretical" 4 "econometric_methods" 5 "review_or_synthesis" 6 "other"
label define llm_empirical_design 1 "experimental" 2 "quasi_experimental"    ///
    3 "structural" 4 "descriptive_or_correlational"                          ///
    5 "forecasting_or_calibration" 6 "not_empirical"
* "proposes_novel_policy" does not occur yet - spelling assumed
label define llm_primary_policy_category 0 "none" 1 "proposes_novel_policy"  ///
    2 "causal_effect_of_policy" 3 "descriptive_fact"                         ///
    4 "unintended_consequences" 5 "predicts_effects_with_models"             ///
    6 "cost_benefit_or_welfare" 7 "identifies_mechanisms"                    ///
    8 "impacts_on_specific_groups"
label define llm_policy_reference 0 "none" 1 "existing_policy"               ///
    2 "proposed_or_hypothetical_policy" 3 "both"
label define oa_status 1 "gold" 2 "diamond" 3 "hybrid" 4 "bronze"            ///
    5 "green" 6 "closed"

foreach v in llm_item_type llm_research_type llm_empirical_design            ///
             llm_primary_policy_category llm_policy_reference oa_status {
    local lab : variable label `v'
    encode `v', gen(temp) label(`v') noextend
    order temp, after(`v')
    drop `v'
    rename temp `v'
    if `"`lab'"' != "" label variable `v' `"`lab'"'
}

* Journal: numeric ID (alphabetical, so aea_pp = 1 is the base) with short
* display names for tables and figures
encode journal_key, gen(journal_id)
order journal_id, after(journal_key)
label variable journal_id "Journal"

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
    assert `"`nm_`k''"' != ""
    label define journal_id `l' `"`nm_`k''"', modify
}

encode primary_topic, gen(primary_topic_id)
order primary_topic_id, after(primary_topic)
label variable primary_topic_id "OpenAlex primary topic"


*------------------------------------------------------------------------------
* 3d. Dates: YYYY-MM-DD from the pipeline (DD/MM/YYYY if re-saved in Excel)
*------------------------------------------------------------------------------
foreach v in publication_date harvest_date {
    gen temp = date(`v', "YMD")
    replace temp = date(`v', "DMY") if missing(temp) & `v' != ""
    assert !missing(temp) if `v' != ""
    format temp %td
    order temp, after(`v')
    drop `v'
    rename temp `v'
}
assert year(publication_date) == publication_year


*------------------------------------------------------------------------------
* 3e. Checks on the policy-citation variables
*------------------------------------------------------------------------------
assert missing(policy_cites) == (doi == "")
assert inrange(publication_year, 2016, 2025)

assert policy_cited_any == (policy_cites > 0)                 if !missing(policy_cites)

* Tiers: nested, t4 = total, each indicator matches its count
assert policy_cites == policy_cites_t4                        if !missing(policy_cites)
assert policy_cites_t1 <= policy_cites_t2 & policy_cites_t2 <= policy_cites_t3 ///
    & policy_cites_t3 <= policy_cites_t4                      if !missing(policy_cites)
forvalues t = 1/4 {
    assert policy_cited_t`t' == (policy_cites_t`t' > 0)       if !missing(policy_cites)
}

* Entry-tier and region splits each sum to the total; tier 1 splits by type
assert policy_cites == policy_cites_gov_leg_jud + policy_cites_central_bank  ///
    + policy_cites_igo + policy_cites_think_tank_ngo          if !missing(policy_cites)
assert policy_cites == policy_cites_us + policy_cites_europe                 ///
    + policy_cites_international + policy_cites_other_region  if !missing(policy_cites)
assert policy_cites_t1 == policy_cites_gov_leg_jud            if !missing(policy_cites)
assert policy_cites_t1 == policy_cites_government + policy_cites_legislative ///
    + policy_cites_judicial                                   if !missing(policy_cites)

assert policy_years_to_first_cite == policy_first_cite_year - publication_year ///
    if !missing(policy_first_cite_year)

* Known gap (reported, not enforced): 32 cited papers have no first-citation
* year because their citing documents are undated
count if policy_cites > 0 & !missing(policy_cites) & missing(policy_first_cite_year)
di as text "Cited papers with no first-citation year: " r(N)

* Policy evaluation is computed from other codes
assert llm_policy_evaluation == ((llm_cat_causal_effect_of_policy            ///
    | llm_cat_unintended_consequences) & inlist(llm_empirical_design, 1, 2, 3)) ///
    if !missing(llm_research_type)

* Some papers are cited in policy before journal publication (working-paper
* versions), so years-to-first can be negative
gen byte policy_cited_prepub = policy_years_to_first_cite < 0                ///
    if !missing(policy_years_to_first_cite)
label values policy_cited_prepub yesno
label variable policy_cited_prepub "First policy citation before publication year"
order policy_cited_prepub, after(policy_years_to_first_cite)


*------------------------------------------------------------------------------
* 3f. Derived variables used in analysis
*     Standardised (mean 0, SD 1 over non-missing) and ln(1 + x) for counts.
*     ln(1 + x) keeps papers with zero citations, which plain ln() would drop.
*------------------------------------------------------------------------------
local citevars policy_cites policy_cites_t1 policy_cites_government          ///
    policy_cites_legislative policy_cites_central_bank policy_cites_igo      ///
    policy_cites_think_tank_ngo
foreach v in `citevars' cited_by_count abs_flesch_reading_ease {
    qui sum `v'
    gen `v'_std = (`v' - r(mean)) / r(sd)
    label variable `v'_std "`v' (standardised)"
}
foreach v in `citevars' cited_by_count {
    gen ln1p_`v' = ln(1 + `v')
    label variable ln1p_`v' "ln(1 + `v')"
}


*==============================================================================
* 4. Save
*==============================================================================
isid openalex_id
compress
label data "Overton master dataset: one row per paper"
note: Built by analysis/01_build_master.do from `papers', `authors' and `s100' on `c(current_date)'.
sort journal_key publication_year openalex_id

describe, short
tab journal_id
summarize policy_cites policy_cited_any cited_by_count fwci n_authors in_sample100

save "analysis/output/overton_master.dta", replace

log close
