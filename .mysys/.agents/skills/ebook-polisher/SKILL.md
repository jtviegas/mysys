---
name: ebook-polisher
description: Process and clean ebook batches in a book library, especially new files in `toSort/`. Use when asked to fix, clean, rename, deduplicate, or sort book files (PDFs/ePubs). Renames to `Title Edition___Author_Year.ext`, deduplicates across the library (keeping the latest edition; preferring the ePub only when editions tie), and sorts books into domain folders by topic. Applies to personal libraries like `library/` (this duplicates its `AGENTS.md`; that file, when present, is the authoritative local copy).
---

# Ebook Polisher

Process personal ebook libraries. Canonical rules are in `library/AGENTS.md` when this is
run inside a library; follow those. The full rule set is reproduced below for portability.

## Workflow (for each new batch, usually in `toSort/`)
1. **Rename** each file to `Title Edition___Author_Year.ext` using real metadata.
2. **Deduplicate** across the whole library (edition + format rules).
3. **Sort** the remaining unique books into their domain folder.
4. Append every rename to the folder's `rename_map.tsv` (tab-separated `old<TAB>new`).
5. Verify afterwards; avoid destructive deletes until checks pass.

## Naming convention
`Title Edition___Author_Year.ext`
- Title: cleaned book title; replace `:` and SMB-invalid chars with a space; strip
  publisher/garbage suffixes (`(for True Epub)`, `(Final)`, `(Author)`).
- Edition folded into the title where relevant (e.g. `... 2nd Edition`).
- Author: full list, `, `-separated. Year: 4-digit edition year.
- Empty author → leave blank; empty year → trailing `_`.
- Never use `:`, `<`, `>`, `"`, `|`, `\`, `/`, `?`, `*`, or leading/trailing spaces
  (SMB/GVFS mount rejects/invalidates them).

## Metadata source
| Format | Primary source |
|---|---|
| `.epub` (zip) | `unzip -p <file> '*.opf'` → `dc:title`, `dc:creator`, `dc:date` |
| `.pdf` | `pdfinfo -meta` (XMP) + first page (`pdftotext -f 1 -l 2`) |
| libgen name | `Author - Title_subtitle (Year, Publisher) - libgen.li.ext` |
| Anna's Archive name | `Title -- Author -- Edition, Year -- Publisher -- isbn13 -- md5 -- Anna's Archive.ext` |
| cryptic `annas-arch-<md5>` | metadata first; else first-page/cover |

- Author: prefer the parsed filename author over metadata (complete list).
- Wash junk: `<rdf:…>`, `welcome.html`, trailing commas, double spaces, `[...]` aliases,
  `&`→`and`. Beware metadata titles that are actually a chapter title.

## Deduplication (order matters)
1. Identify duplicates by `md5sum` **and** by same author + **first 4 title words**
   (catches subtitle variants).
2. **Edition rule first:** different editions → keep all (they're different books).
   Never delete a newer edition to keep an older one.
3. **Format rule (only when editions tie):** if the same book/same edition is both
   `.epub` and `.pdf`/`.mobi`/`.zip`/`.prc`, keep the `.epub`.
4. Prefer the copy already out of `toSort/` when contents are identical.
5. Also delete files under 10 kB and leftover true duplicates.
6. Confirm the edition before deleting any file.

## Domain folders
| Folder | Definition |
|---|---|
| `ai` | Data science & AI: ML, deep learning, LLM/NLP, transformers/GPT, agents, RL, statistical learning, forecasting, MLOps, computer vision, gen AI, causal inference |
| `data` | Data engineering: warehouses/lakes, Kafka/Spark/Flink, streaming, ETL, Beam/Glue/EMR, data mesh/fabric, governance/quality/catalog/contracts, Snowflake/BigQuery/Cassandra, Delta Lake |
| `cs` | Programming, software, algorithms, OS, web/front-end, tooling |
| `cloud&devops` | AWS/Azure/GCP, Kubernetes, Docker, Terraform, CI/CD, serverless, observability |
| `finance` | Investing, trading, quant, banking, economics, options/derivatives, markets |
| `math` | Pure math, linear algebra, calculus, probability, statistics, stochastic |
| `health` | Medicine, psychology/self-help, mindfulness/PTSD, fitness, nutrition |
| `mgnt&biz` | Management, business, leadership, career, lean/Toyota, startups, negotiation, marketing |
| `security` | Security, hacking/pentesting, cryptography, OSINT |
| `engineering` | Hardware, electronics, IoT, blockchain, quantum, manufacturing |
| `assorted` | Everything else: fiction, biography, history, social science, art, travel |
| `papers` | Academic papers / reports |
| `web` | (reserved; web books → `cs`) |

Sort by the book's topic; e.g. Spark "for ML" → `ai`, Spark infra → `data`.

## Filesystem safety (SMB/GVFS)
- `rm` is permanent (no recycle bin). Prefer moving duplicates to a `_trash/` folder and
  always verify editions before removing anything.
- Invalid filename chars must not be written (see Naming convention).
- Hashing over the share is slow; batch it and verify afterwards.