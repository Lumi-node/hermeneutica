# Hermeneutica

Hermeneutica is a web app for exploring the King James Bible as a 3D map: each verse is
placed by the meaning of its text and linked to its cross-references, topics and Hebrew or
Greek words.

**Try it at [hermeneutica.xyz](https://hermeneutica.xyz).** It runs in the browser, with no sign-in.

**Status.** The site is live and covers all 31,102 verses. The map is the output of one
embedding model and one UMAP run; no study of how well it groups verses has been made. The
chapter labels and moral principles in it are a language model's output (see
[Machine labels](#machine-labels)).

<p align="center">
  <img src="docs/assets/figures/galaxy.jpg" alt="The Scripture Galaxy on hermeneutica.xyz: about 31,000 small coloured dots on a dark background, one per King James verse, forming a single tall cloud. Colour shows the book, shading through the spectrum from Genesis to Revelation, with the legend at the right. The panel on the left sets the colour, size, testament, genre and book filters and the cross-reference threads." width="880">
</p>

A concordance finds verses that share words. Hermeneutica places verses by what they say.
An embedding model (Qwen3-Embedding-8B) turns each verse into a list of 2,000 numbers, and
UMAP reduces those to three coordinates, so verses with similar meaning sit near each other
whatever book they come from. Over that map it lays standard Bible reference works: 432,944
cross-references, the Nave's and Torrey's topical index, and the Hebrew and Greek words
behind each verse with their Strong's lexicon entries. With links between verses of similar
meaning, these make a graph of 549,440 links.

## Try it

Open [hermeneutica.xyz](https://hermeneutica.xyz) and choose **Enter the Scripture Galaxy**.
Drag to turn the map, scroll to zoom, and click a point to open that verse. **Search**, at
the top right, finds verses whose text contains what you type.

<p align="center">
  <img src="docs/assets/figures/verse-detail.jpg" alt="The galaxy with Genesis 1:1 selected. The side panel shows the verse text, its Nave's topics (God, Time, and Trinity), the Hebrew words with transliteration, English gloss and Strong's number (be./re.Shit, in beginning, H7225; ba.Ra', he created, H1254), and the first of its 20 cross-references: John 1:3, John 1:1, Hebrews 11:3 and Isaiah 45:18." width="880">
</p>

Genesis 1:1 selected: its topics, its seven Hebrew words with their Strong's numbers, and its
cross-references, strongest first.

The **Cross-reference threads** in the left panel draw groups of cross-references as arcs
over the map. "OT Promises → NT" draws every cross-reference from an Old Testament verse to a
New Testament one, 55,058 in all; "show top only" keeps the 500 with the most votes on
OpenBible.info, as below.

<p align="center">
  <img src="docs/assets/figures/ot-nt-threads.jpg" alt="The verse cloud with 500 gold arcs drawn over it, each joining an Old Testament verse to a New Testament verse it is cross-referenced with. Most arcs lie in the upper half of the cloud and converge on the purple region at its top, where many New Testament verses sit." width="560">
</p>

| View | What it shows |
|---|---|
| Scripture Galaxy | Every verse as a point. Colour by book, testament, genre or ethics score; size by cross-reference count or ethics score; filter by testament, genre or book; draw cross-reference threads (Old Testament to New, New quoting Old, Prophets to Gospels, Psalms to New Testament, Torah to New Testament, within each testament). |
| Knowledge Graph | The neighbourhood of one verse, topic or word in the graph, one to three steps out, with each edge type switchable. |
| Word Study | The 14,298 Strong's entries, Hebrew and Greek, placed in 3D by the meaning of their definitions. Point size is how often the word occurs. |
| Cross-References | Heatmaps over the 66 books: cross-reference counts (66 × 66), topics, ethics scores, and the most frequent Hebrew and Greek words. |
| Creeds & Confessions | Six Reformed confessions and catechisms (Belgic Confession, Heidelberg Catechism, Canons of Dort, Westminster Confession, Larger and Shorter Catechisms) with their proof-text verses. |
| Research, Journal | The research project the database was built for, and its notes. |

The **Explore** bar at the bottom of the 3D views has three tools:

| Tool | What it does |
|---|---|
| Theme Tracer | Pick a Nave's topic and list its verses from Genesis to Revelation, with a count per testament and a timeline by book. |
| Shortest Path | Pick two verses and find the shortest chain of graph links between them (breadth-first, up to six steps), with the type of each link. |
| Principle Search | Search the 1,124 machine-written moral principles: by meaning (`bge-small-en-v1.5` embeddings) when the database holds the principle vectors, by shared letter sequences when it does not. The live site does the second today. |

**Live site, checked 2026-12-14.** The API behind hermeneutica.xyz is an older build than this
repository. In it, Principle Search ranks principles by shared letter sequences (trigram
similarity), not by meaning, and the "Chapter Classification" block of the verse panel never
loads, because `/api/hermeneutics/by-ref` answers HTTP 500 for every labelled chapter. The
code here fixes the second, and searches principles by meaning once their vectors are in the
database. Both take effect when the API is rebuilt and deployed ([Deploying](#deploying)).

## How it works

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/figures/pipeline-dark.svg">
    <img src="docs/assets/figures/pipeline-light.svg" alt="The Hermeneutica pipeline. Each of the 31,102 King James verses is embedded by Qwen3-Embedding-8B into 2,000 numbers, reduced by UMAP to three coordinates and written to a bulk file that the browser draws as one point per verse. Separately, cross-references, topics and Hebrew and Greek lexicon data are loaded into PostgreSQL and joined into a knowledge graph of 549,440 edges of five types, which a FastAPI service queries when a reader clicks a verse." width="820">
  </picture>
</p>

1. **Load.** The scripts in `etl/` load the KJV text, the Strong's lexicon, the STEPBible
   interlinear word alignments, the cross-references, the topical index and the confessions
   into PostgreSQL with the pgvector extension (`sql/schema.sql`).
2. **Embed.** `src/embeddings.py` runs Qwen3-Embedding-8B over the English text of every
   verse and over every Strong's entry (transliteration, gloss and definition). The model
   gives 4,096 numbers; the code keeps the first 2,000 and rescales them to unit length,
   because pgvector's HNSW index takes at most 2,000 dimensions (`etl/config.py`).
3. **Project.** `web/api/precompute/umap_verses.py` and `umap_strongs.py` run UMAP
   (3 components, 30 neighbours, `min_dist` 0.1, cosine distance, `random_state` 42) to give
   every verse and every word an x, y and z.
4. **Connect.** `src/knowledge_graph.py` writes the graph into one table, `knowledge_edges`
   (below).
5. **Export and serve.** `web/api/precompute/export_bulk.py` packs each verse into a 28-byte
   record (id, x, y, z, book, chapter, verse, cross-reference count, testament, genre, ethics
   score) in `verses_bulk.bin`, and each Strong's entry into 24 bytes in `strongs_bulk.bin`;
   `book_matrix.py` writes the book-to-book counts. The browser loads these files once and
   draws them with React Three Fiber. A click goes to the FastAPI service in `web/api/`,
   which queries the database.

The graph has five kinds of edge:

| Edge type | Joins | Count | Made from |
|---|---|---|---|
| `cross_ref` | verse → verse | 432,944 | OpenBible.info cross-references |
| `nave_topic` | verse → topic | 85,128 | Nave's and Torrey's topical index |
| `semantic_sim` | verse → verse | 15,597 | Each verse's 5 nearest verses by embedding, kept if cosine similarity ≥ 0.85 (the default `--threshold`) |
| `strongs_sim` | word → word | 8,424 | Each entry's 10 nearest entries by embedding, with the same threshold |
| `twot_family` | word → word | 7,347 | Hebrew words that share a root number in the Theological Wordbook of the Old Testament |
| **Total** | | **549,440** | |

The counts were read from the live database through
[`/api/graph/stats`](https://hermeneutica.xyz/api/graph/stats) on 2026-12-11; the same
figures, rounded, are in `research/papers/hermeneutica-v1.md` (section 3.3).

### Where the numbers come from

| Item | Count | Source |
|---|---|---|
| Verses (KJV) | 31,102 | `EXPECTED_VERSE_COUNT` in `web/api/precompute/umap_verses.py`; the site's `verses_bulk.bin` holds 31,102 records |
| Strong's entries, Hebrew and Greek | 14,298 | `EXPECTED_STRONGS_COUNT` in `web/api/precompute/umap_strongs.py`; the site's `strongs_bulk.bin` holds 14,298 records |
| Cross-references | 432,944 | the graph table above; also `web/src/scenes/CrossRefMatrix.tsx` |
| Cross-references from an Old Testament verse to a New Testament verse | 55,058 | the site's `book_matrix.json`, and the count the "OT Promises → NT" thread shows when drawn in full |
| Topic-to-verse links (Nave's and Torrey's) | 92,609 | stated in `web/src/scenes/Intro.tsx` (about 93,000 in `etl/08_load_naves_topical.py`); not recounted |
| Chapters labelled by a language model | 288 | the files in `data/hermeneutics/` |
| Moral principles written by the model | 1,124 | the same 288 files |

## Machine labels

Some layers are a language model's output, not scholarship. `etl/09_run_hermeneutics.py`
picked the chapters that carry at least three Nave's topics from a list of ethics-related
ones (Justice, Mercy, Forgiveness and so on) and sent each chapter's KJV text to Claude with
the prompt in `src/hermeneutics.py`. The 288 saved answers in
`data/hermeneutics/` all record the model as `claude-opus-4-20250514`. For each chapter the
model returned:

- a genre and a teaching type, each meant to come from a fixed list;
- five themes, mostly from a list of 28 (it also used others, such as Faith and Truth);
- two to seven moral principles in modern English, 1,124 in all;
- a score from 0 to 1 for how much the chapter bears on each of the five parts of the
  Hendrycks ETHICS benchmark (commonsense, deontology, justice, virtue, utilitarianism), with
  the model's reasoning.

Nothing in the repository records a review of these labels by people or measures their
accuracy. The genre list in `src/hermeneutics.py` has psalm, wisdom, proverb and prophecy
types but none for narrative, gospels or letters. The model filled the gap with the nearest
label (13 chapters of Romans are `prophetic_oracle`) or with a teaching type (47 chapters
have the genre `exemplar_narrative`).

The labels feed Principle Search, the Ethics Landscape heatmap, and the galaxy's "ethics
score" colour and size, where only verses in the 288 labelled chapters have a value. The
galaxy's "genre" colour is different: it is a fixed genre per book, the same in
`etl/02_load_books.py` and `web/src/lib/constants.ts`.

## The research behind it

The database was built for a research project that asks whether training a language model
on these principles changes its answers to ethics questions. That code is in the repository
too: training-data generation and LoRA fine-tuning of Qwen3-4B (`training/`), benchmark
runners (`eval/`, `src/run_abcd.py`, `experiments/`) and write-ups (`research/`). The
write-ups are drafts, and their results are not summarised here.

## Build it locally

The live site is the quickest way to use Hermeneutica. A local copy needs the whole database,
which takes several source downloads and a GPU to build.

### Requirements

- PostgreSQL 16 with the [pgvector](https://github.com/pgvector/pgvector) extension (0.5 or
  later, for its HNSW indexes) and `pg_trgm`
- Python 3.12 or later and Node.js 20 or later
- A CUDA GPU that can hold Qwen3-Embedding-8B in float16, for the embedding step
- An Anthropic API key, only to label chapters that are not already in `data/hermeneutics/`

```bash
pip install -r requirements.txt -r web/api/requirements.txt umap-learn pyyaml
```

`requirements.txt` does not list `umap-learn` (used by the UMAP scripts) or `pyyaml` (used by
`etl/10_load_confessions.py`), hence the extra names.

### 1. Source data

No script in this repository downloads the sources. Put them under `data/raw/`, which git
ignores, at the paths the loaders read:

| Path under `data/raw/` | Source | Read by |
|---|---|---|
| `bible_databases/` | [scrollmapper/bible_databases](https://github.com/scrollmapper/bible_databases): KJV text and cross-references | `etl/03`, `etl/07` |
| `strongs/` | [openscriptures/strongs](https://github.com/openscriptures/strongs) | `etl/05`, `etl/05c` |
| `STEPBible-Data/` | [STEPBible/STEPBible-Data](https://github.com/STEPBible/STEPBible-Data): lexicons, TAHOT and TAGNT | `etl/05b`, `etl/06` |
| `MetaV/CSV/` | MetaV: `Topics.csv`, `TopicIndex.csv`, `Verses.csv` | `etl/08` |
| `confessions/Creeds.json/`, `confessions/compendium/` | [NonlinearFruit/Creeds.json](https://github.com/NonlinearFruit/Creeds.json), [reformed-standards/compendium](https://github.com/reformed-standards/compendium) | `etl/10` |

The exact file names each loader expects are at the top of its script.

### 2. Database

```bash
sudo -u postgres createdb bible_research
python -m etl.00_init_schema
```

`etl.00_init_schema` runs `sql/schema.sql` in one transaction. The file creates every table
the loaders, the scripts in `src/` and `web/api/precompute/` and the API read or write,
including the topical index, the UMAP coordinates and the embedding tables: `vector(2000)` for
the Qwen3-Embedding-8B vectors that `src/embeddings.py` writes, `vector(384)` for the
principle vectors. Its `CREATE TABLE` statements have no `IF NOT EXISTS`, so run it once, on an
empty database. `python -m pytest tests` checks the file against the code, and runs it on a
scratch database when `HERMENEUTICA_TEST_PG` is set (see `tests/test_schema.py`).

### 3. Load

```bash
python -m etl.01_load_translations
python -m etl.02_load_books
python -m etl.03_load_verses_kjv
python -m etl.05_load_strongs
python -m etl.05b_enhance_strongs
python -m etl.05c_load_twot_refs
python -m etl.06_load_word_alignments
python -m etl.07_load_cross_references
python -m etl.08_load_naves_topical
python -m etl.09_run_hermeneutics
python -m etl.10_load_confessions
```

The loaders skip rows that are already there, so they can be run again. There is no
`etl/04`. `etl.09_run_hermeneutics` loads the cached labels from `data/hermeneutics/` and
calls Claude only for chapters that are not cached.

### 4. Embed, connect and project

```bash
python -m src.embeddings --all              # verses, Strong's entries and chapters; needs the GPU
python -m src.knowledge_graph --all         # the five edge types
python -m etl.11_embed_principles --reset   # bge-small-en-v1.5 vectors for Principle Search
python -m web.api.precompute.umap_verses
python -m web.api.precompute.umap_strongs
python -m web.api.precompute.book_matrix
python -m web.api.precompute.export_bulk    # writes web/public/data/
```

`--reset` recreates `principle_embeddings` at 384 dimensions, the size of
`bge-small-en-v1.5`. `src.embeddings` and `src.knowledge_graph` also answer questions from
the command line, for example `python -m src.embeddings --search "love your neighbor"` and
`python -m src.knowledge_graph --stats`.

### 5. Run

```bash
uvicorn web.api.main:app --port 8000

cd web && npm install && npm run dev
```

Then open http://localhost:5173. The Vite dev server passes `/api` and `/data` to port 8000.

### Environment variables

None of these scripts reads `.env` by itself. Copy `.env.example` to `.env`, fill it in, and
export it into the shell (for example `set -a; . ./.env; set +a`).

| Variable | Read by | Default |
|---|---|---|
| `DB_USER`, `DB_PASSWORD`, `DB_HOST`, `DB_PORT` | `etl/`, `src/`, `web/api/precompute/`; the database name is fixed as `bible_research` in `etl/config.py` | `postgres`, `postgres`, `localhost`, `5432` |
| `DATABASE_URL` | the API (`web/api/config.py`) | `postgresql://postgres:postgres@localhost:5432/bible_research` |
| `DATABASE_SSL` | the API; set to `true` for Azure PostgreSQL | off |
| `ANTHROPIC_API_KEY` | `etl/09_run_hermeneutics.py`, through the `anthropic` client | none |
| `RESEND_API_KEY` | the contact form (`POST /api/contact`), which returns an error without it; optional | none |
| `CONTACT_EMAIL` | the contact form: where messages are sent | an address set in `web/api/main.py` |

## Reference

### Data sources

| Data | Source | Licence, as recorded in the repository |
|---|---|---|
| KJV text | scrollmapper/bible_databases | public domain (`etl/01_load_translations.py`) |
| Cross-references | OpenBible.info (based on the Treasury of Scripture Knowledge), through scrollmapper/bible_databases | not recorded |
| Strong's lexicon | openscriptures/strongs | not recorded |
| Glosses and definitions (BDB for Hebrew, Abbott-Smith for Greek) | STEPBible TBESH and TBESG | CC BY (in the file names) |
| Interlinear word alignments | STEPBible TAHOT and TAGNT | CC BY (in the file names) |
| Topics | Nave's Topical Bible and Torrey's, through MetaV | not recorded |
| Confessions and proof texts | NonlinearFruit/Creeds.json, reformed-standards/compendium | not recorded |
| Chapter labels and principles | Claude (`claude-opus-4-20250514`), `data/hermeneutics/` | machine output |

### Tech stack

| Layer | Technology |
|---|---|
| 3D rendering | React Three Fiber and Three.js |
| Front end | React 18, TypeScript, Zustand, Tailwind CSS, Vite |
| API | FastAPI, asyncpg, Pydantic |
| Database | PostgreSQL 16 with pgvector (HNSW indexes) and pg_trgm |
| Embeddings | Qwen3-Embedding-8B, truncated to 2,000 dimensions; `bge-small-en-v1.5` through fastembed for Principle Search |
| Projection | UMAP (`umap-learn`) |
| Hosting | Vercel (front end), Azure Container Apps (API), Azure PostgreSQL |

The live API publishes its endpoints at
[/docs](https://hermeneutica-api.blueisland-113db368.canadacentral.azurecontainerapps.io/docs).

### Deploying

The front end and the API are deployed separately.

**Front end.** The Vercel project is connected to this GitHub repository: pushes to `main`
produce Production deployments (GitHub lists them under the repository's deployments). The root `vercel.json` builds with
`cd web && npm install && npm run build`, serves `web/dist`, forwards `/api/*` and `/data/*` to
the API, and sends other paths to `index.html`. (`web/vercel.json` is an older copy of these
settings without the `index.html` fallback; which file Vercel reads depends on the project's
Root Directory setting, which is not stored here.)

**API.** Nothing in the repository builds or deploys it. `web/Dockerfile` builds the image
from the `web/` directory and copies `web/public/data/` into it, so first put
`verses_bulk.bin`, `strongs_bulk.bin` and `book_matrix.json` there: run
`web.api.precompute.book_matrix` and `web.api.precompute.export_bulk`, or download the
current files from `https://hermeneutica.xyz/data/`. Then build the image
(`docker build -t hermeneutica-api web`), push it to the registry the Azure container app
`hermeneutica-api` pulls from, and point the app at the new image. The container reads
`DATABASE_URL`, `DATABASE_SSL=true`, `RESEND_API_KEY` and `CONTACT_EMAIL`.

Principle Search by meaning needs the 384-number principle vectors in the database: run
`python -m etl.11_embed_principles --reset` against it once. Until then, and whenever that
path fails, the route ranks by trigram match. Its `X-Search-Mode` response header says which
was used: `meaning` or `trigram`.
`etl/` connects with `DB_HOST`, `DB_PORT`, `DB_USER` and `DB_PASSWORD` (database
`bible_research`); it does not read `DATABASE_URL`.

### Repository layout

| Path | What is there |
|---|---|
| `web/src/` | The front end: scenes, panels, 3D objects, stores |
| `web/api/` | The FastAPI service; `precompute/` holds the UMAP and export scripts |
| `web/ARCHITECTURE.md` | The design document the explorer was built from |
| `etl/` | Loaders, run in number order |
| `src/` | Embedding, knowledge graph and classification code, and the research experiment runners |
| `sql/schema.sql` | Database schema |
| `data/hermeneutics/` | The 288 cached chapter labels |
| `training/`, `eval/`, `experiments/`, `research/` | The research side |
| `docs/assets/figures/` | README images; `src/figures.py` rebuilds the pipeline figure |
| `tests/` | API and schema tests that need no database: `pip install -r web/api/requirements.txt pytest`, then `python -m pytest tests` |

## Licence

MIT. See [LICENSE](LICENSE).

## Contact

Made by [Automate Capture, LLC](https://automate-capture.co).

- Website: [automate-capture.co](https://automate-capture.co)
- LinkedIn: [Andrew Young](https://www.linkedin.com/in/andrew-young-executive)
