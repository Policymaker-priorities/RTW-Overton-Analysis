# Handover: Overton Analysis

*Written 2 November 2026 by Xavier Fletcher, at the end of their time on the project. Updated 23 December 2026: citations for the full first cut, the Stata master dataset, the human-coding form, and the plan for abstracts and authors' JEL codes.*

**The question:** what types of economics research are more likely to be cited in policy documents? This is a predictive exercise, not a causal one. The end product is a set of graphs for the website, based on likelihood of citation.

**Companion project:** policymakers' statements, in [RTW-Speech-Scanner-V1](https://github.com/xav-fl/RTW-Speech-Scanner-V1).

## Where things stand

| Step | Status |
|---|---|
| 1. Collect papers from OpenAlex | **First cut done:** 20 journals, 2016–2025, 16,147 papers. **Full scope started:** 101 journals, 1986–2025 (102 config rows, because European Finance Review is the earlier name of Review of Finance and has its own OpenAlex record) |
| 2. Code paper characteristics with an LLM | **Pilot only:** 195 papers coded. Codebook v0.2 is still a draft; the human check is under way with a web form (step 2 below) |
| 3. Add policy citations from Overton | **Done for the first cut:** all 16,109 papers with a DOI, from the export of 29 October 2026. That export is too large for GitHub and is kept in the shared Dropbox (see the README, Stage 3) |
| 4. Clean and merge | **Done for the first cut:** `data/analysis/01_build_master.do` builds `overton_master.dta`, one row per paper, with author names, institutions and countries merged in and a flag for the 100-paper sample |
| 5. Regressions and graphs | **Started:** `data/analysis/02_analysis.do` has journal-effect regressions and coefficient plots by type of citing organisation |

## What to do next

1. **Finish the top-100 harvest.** Paused on purpose on 2 November 2026 with a small part done; about 257,000 works are expected, needing roughly 12,600 requests (about 1.5 hours, over two days of allowance). Running it costs only OpenAlex allowance. The commands are in the README under "Top-100 journals, 40 years"; use `--no-estimate` to resume, which skips finished journal-years. It stops when the daily allowance runs out (exit code 3), so run it again the next day. Then run `normalise`, `filter` and `report` with the same `--root`, and check the filter still works on older papers.
2. **Get the codebook signed off.** Hand-code the 100-paper validation sample with the [validation coding form](https://claude.ai/artifact/Lm74ga6jE1s1X5fRZhfoWL) (ask Matthew for access). It shows each paper as the model saw it, saves each coder's answers separately, and downloads a CSV: save it as `data/review/llm_validation_sample_coded_<initials>.csv` and run `overton llm-agreement --human <that file>`, then refine the codebook. JEL codes are not hand-coded (see step 4). Do this before step 5, because a codebook change means re-coding.
3. **Fill in missing abstracts and the authors' own JEL codes, in one pass.**
   - *Abstracts:* 4,586 papers (28%) have no usable abstract; 3,509 of them are in J. Econometrics, JFE, JME and JAE, which do not pass abstracts to OpenAlex.
   - *Authors' JEL codes:* only 2,165 papers (13%) have them, and only because AEA journals print them in the abstract; OpenAlex has none. Most other journals publish author-chosen codes on the article page or in the PDF.
   - *Sources to try:* Elsevier's API through Warwick (Scopus / ScienceDirect) for the four Elsevier journals, which covers both abstracts and JEL codes; RePEc/IDEAS, which indexes most of the 20 journals and often lists JEL codes; Semantic Scholar and Crossref for abstracts (often missing for Elsevier). Test coverage on about 50 DOIs per journal before writing a fetch step.
   - *How to add them:* as a new pipeline step that writes the fetched abstract and codes with their source (e.g. `abstract_source`, `jel_codes_author_source`), keeping the OpenAlex values when present. Then recompute the readability measures for papers that gained an abstract, and re-code papers that were coded from the title only.
4. **Codebook v0.3 before the full run.** Change how the primary JEL code is chosen: where the authors' codes are known, the model picks the primary code from the authors' list (author lists are not ranked, so the first code listed is not necessarily the main one); the model codes JEL itself only where there are no author codes. This changes the prompt, so it needs a new codebook file and `LLM_CODEBOOK_VERSION` bump, together with any changes from the human check. Agreement on the existing check is good: among 29 coded papers with author codes, the model's primary field is one of the authors' fields in 97%.
5. **Code everything:** `overton llm-run --all`, then `llm-assemble`. At v0.2 rates this is about $0.03 per paper at API prices, so about $500 for the remaining 16,000 papers, or about half that through Message Batches (`llm-submit` / `llm-collect`), which is the realistic route at this scale. Agree whose API key pays before starting.
6. **Overton exports for any wider scope.** The 29 October export covered 16,009 DOIs in one file, so the earlier limit of about 1,000 DOIs per export may have been raised; check before planning batches for the top-100 journals.
7. **Rebuild the master dataset and extend the analysis:** re-run `overton overton-merge` after any new export, then `01_build_master.do` and `02_analysis.do`. The project leads planned to discuss the analysis at this point.

## Decisions already made

- **Citation tiers are nested:** T1 government and legislature, T2 adds central banks, T3 adds intergovernmental organisations, T4 adds think tanks and NGOs.
- **Academic working-paper series never count** (NBER, IZA, CESifo and so on). Overton files these as think tanks. A fifth "everything" tier was explicitly rejected.
- **Working papers from policy institutions do count** (tiers 1–3). They make up about a third of pilot citations, but only 6 of the 63 cited papers depend on them entirely.
- **Central banks get their own tier** because Overton files them as government, and they make up about half of "government" citations. Identified by name; "Banka Slovenije" added after checking the full export (December 2026).
- **Judicial bodies count in tier 1** (decided 23 December 2026): in the full export, the "Justice Department" (45 documents) and the Cour des Comptes (10).
- **Tier 1 is also reported by type:** `policy_cites_government`, `policy_cites_legislative` and `policy_cites_judicial`, alongside the combined tier-1 count.
- **Primary JEL code from the authors' own codes where available** (decided 23 December 2026; see step 4). JEL codes are therefore not part of the human check.
- **Large files:** Overton exports over GitHub's 100 MB limit stay in the shared Dropbox and are read through `OVERTON_RAW_DIR`; the citation links are written gzipped (`policy_citation_links.csv.gz`).

## Known problems

- **Abstract gap:** 28.1% of the 16,147 papers have no abstract, and 77% of those are in JAE, JFE, JoE and JME. Coding will therefore be thin for those journals, which biases comparisons. Plan in step 3 above; untested so far.
- **Undated citations:** 32 cited papers have no first-citation year, because their citing documents are undated in Overton.
- **Admin items:** 583 kept papers with no listed authors are flagged but still included. They need a decision.
- **Spot checks:** the samples in `data/review/` may never have had their human check.
- **Stale files:** `reports/LLM_CODING_REPORT.md` describes the old v0.1 run. `papers_coded.csv` and `sample_merged.csv` are not in the README's data table.

## Access you will need

- **GitHub:** this repository is public under Xavier's personal account (`xav-fl`). Pushing needs collaborator access or a transfer.
- **Overton:** through Warwick's subscription, using the web interface.
- **OpenAlex:** your own API key in `OPENALEX_API_KEY`.
- **Claude:** a Claude Code sign-in (the default, which counts against plan limits) or `ANTHROPIC_API_KEY`. The README covers both.

## Where to find things

| What | Where |
|---|---|
| The data and how to run each stage | [README.md](README.md) |
| Every column in the main table | [DATA_DICTIONARY.md](DATA_DICTIONARY.md) |
| Rules the LLM codes by | [config/llm_codebook_v0.2.txt](config/llm_codebook_v0.2.txt) |
| Citation tier logic | [src/overton/policy_cites.py](src/overton/policy_cites.py) |
| Stata build and analysis | [data/analysis/](data/analysis) (`01_build_master.do`, then `02_analysis.do`) |
| Human-coding form | [Validation coding form](https://claude.ai/artifact/Lm74ga6jE1s1X5fRZhfoWL) |
| Original Stage 1 specification | [OVERTON_STAGE1_BRIEF_v1.md](OVERTON_STAGE1_BRIEF_v1.md) |
