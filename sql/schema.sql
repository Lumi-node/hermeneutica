-- ============================================================
-- Bible Research Database Schema
-- PostgreSQL 16 + pgvector 0.6.0
-- ============================================================

-- Run as superuser:
--   CREATE DATABASE bible_research WITH ENCODING = 'UTF8';
--   \c bible_research

-- Extensions
CREATE EXTENSION IF NOT EXISTS vector;     -- pgvector for embeddings + HNSW
CREATE EXTENSION IF NOT EXISTS pg_trgm;    -- trigram indexing for text search


-- ============================================================
-- 1. CORE TEXT TABLES
-- ============================================================

-- Translation metadata (KJV, Hebrew, Greek, etc.)
CREATE TABLE translations (
    id              SMALLSERIAL  PRIMARY KEY,
    abbreviation    VARCHAR(10)  NOT NULL UNIQUE,
    name            VARCHAR(120) NOT NULL,
    language        VARCHAR(3)   NOT NULL,          -- ISO 639-3: 'eng','heb','grc'
    license         VARCHAR(60)  NOT NULL DEFAULT 'public_domain',
    source_url      TEXT,
    loaded_at       TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- 66 canonical books
CREATE TABLE books (
    id              SMALLSERIAL  PRIMARY KEY,
    name            VARCHAR(30)  NOT NULL UNIQUE,
    abbreviation    VARCHAR(6)   NOT NULL UNIQUE,
    testament       VARCHAR(2)   NOT NULL CHECK (testament IN ('OT','NT')),
    genre           VARCHAR(30)  NOT NULL,           -- Law, History, Wisdom, Prophecy, Gospel, Epistle, Apocalyptic
    book_order      SMALLINT     NOT NULL UNIQUE,    -- 1-66 canonical order
    chapter_count   SMALLINT     NOT NULL
);

-- Chapters (1,189 total)
CREATE TABLE chapters (
    id              SERIAL       PRIMARY KEY,
    book_id         SMALLINT     NOT NULL REFERENCES books(id),
    chapter_number  SMALLINT     NOT NULL,
    UNIQUE (book_id, chapter_number)
);

-- Verse text per translation
-- ~31,102 verses per translation
CREATE TABLE verses (
    id              SERIAL       PRIMARY KEY,
    chapter_id      INTEGER      NOT NULL REFERENCES chapters(id),
    verse_number    SMALLINT     NOT NULL,
    translation_id  SMALLINT     NOT NULL REFERENCES translations(id),
    text            TEXT         NOT NULL,
    UNIQUE (chapter_id, verse_number, translation_id)
);
CREATE INDEX idx_verses_chapter     ON verses (chapter_id);
CREATE INDEX idx_verses_translation ON verses (translation_id);
CREATE INDEX idx_verses_ch_trans    ON verses (chapter_id, translation_id);
CREATE INDEX idx_verses_text_trgm   ON verses USING gin (text gin_trgm_ops);


-- ============================================================
-- 2. STRONG'S CONCORDANCE
-- ============================================================

-- Unified Hebrew (H0001-H8674) + Greek (G0001-G5624) lexicon
CREATE TABLE strongs_entries (
    id                  SERIAL       PRIMARY KEY,
    strongs_number      VARCHAR(10)  NOT NULL UNIQUE,  -- 'H0001', 'G0001'
    language            VARCHAR(3)   NOT NULL CHECK (language IN ('heb','grc')),
    original_word       VARCHAR(60)  NOT NULL,          -- Hebrew/Greek characters
    transliteration     VARCHAR(80)  NOT NULL,
    pronunciation       VARCHAR(120),
    root_definition     VARCHAR(500) NOT NULL,          -- Brief one-line definition
    detailed_definition TEXT         NOT NULL,           -- Full BDB/Thayer entry
    kjv_usage           TEXT,                            -- KJV translation frequency stats
    root_strongs        VARCHAR(10),                     -- Etymology link (self-referencing)
    part_of_speech      VARCHAR(30),                     -- noun, verb, adjective, etc.
    -- Filled by etl/05b_enhance_strongs.py (STEPBible TBESH/TBESG)
    gloss               VARCHAR(200),                    -- short English gloss
    morphology          VARCHAR(30),
    extended_definition TEXT,
    sub_meanings        JSONB,                           -- disambiguated senses
    -- Filled by etl/05c_load_twot_refs.py
    twot_ref            TEXT                             -- e.g. '2304a'; shared base number = word family
);
CREATE INDEX idx_strongs_language ON strongs_entries (language);
CREATE INDEX idx_strongs_root    ON strongs_entries (root_strongs);
CREATE INDEX idx_strongs_def_trgm ON strongs_entries USING gin (detailed_definition gin_trgm_ops);


-- ============================================================
-- 3. INTERLINEAR WORD ALIGNMENT
-- ============================================================

-- Per-word alignment: original language word + Strong's + morphology + gloss
-- Source: STEPBible TAHOT (Hebrew OT) + TAGNT (Greek NT)
-- ~305K Hebrew + ~140K Greek = ~445K rows
CREATE TABLE word_alignments (
    id                  SERIAL       PRIMARY KEY,
    verse_id            INTEGER      NOT NULL,          -- FK to verses (Hebrew/Greek source)
    word_position       SMALLINT     NOT NULL,          -- 1-based position in verse
    original_word       VARCHAR(60)  NOT NULL,          -- Hebrew/Greek as it appears
    strongs_number      VARCHAR(10)  NOT NULL,          -- Links to strongs_entries
    morphology_code     VARCHAR(30),                     -- e.g. 'HVqp3ms'
    english_gloss       VARCHAR(120) NOT NULL,          -- English translation of this word
    transliteration     VARCHAR(80),
    UNIQUE (verse_id, word_position)
);
CREATE INDEX idx_wordalign_verse   ON word_alignments (verse_id);
CREATE INDEX idx_wordalign_strongs ON word_alignments (strongs_number);
CREATE INDEX idx_wordalign_morph   ON word_alignments (morphology_code);


-- ============================================================
-- 4. CROSS-REFERENCES
-- ============================================================

-- ~340K cross-references from OpenBible.info / Treasury of Scripture Knowledge
CREATE TABLE cross_references (
    id                  SERIAL       PRIMARY KEY,
    source_verse_id     INTEGER      NOT NULL,
    target_verse_id     INTEGER      NOT NULL,
    relevance_score     REAL         NOT NULL DEFAULT 0.0
                        CHECK (relevance_score >= 0 AND relevance_score <= 1),
    ref_type            VARCHAR(20)  NOT NULL DEFAULT 'thematic',
    source_ref          VARCHAR(20)  NOT NULL,          -- Original string 'Gen.1.1'
    target_ref          VARCHAR(20)  NOT NULL,
    UNIQUE (source_verse_id, target_verse_id)
);
CREATE INDEX idx_xref_source ON cross_references (source_verse_id);
CREATE INDEX idx_xref_target ON cross_references (target_verse_id);
CREATE INDEX idx_xref_score  ON cross_references (relevance_score DESC);


-- ============================================================
-- 4b. TOPICAL INDEX (Nave's + Torrey's, via MetaV; etl/08_load_naves_topical.py)
-- ============================================================

-- One row per MetaV topic/subtopic; `id` is MetaV's TopicID
CREATE TABLE nave_topics (
    id              INTEGER      PRIMARY KEY,
    topic           VARCHAR(120) NOT NULL,
    subtopic        VARCHAR(200)
);
CREATE INDEX idx_nave_topic ON nave_topics (topic);

CREATE TABLE nave_topic_verses (
    topic_id        INTEGER      NOT NULL,          -- nave_topics.id
    verse_id        INTEGER      NOT NULL,          -- KJV verses.id
    PRIMARY KEY (topic_id, verse_id)
);
CREATE INDEX idx_ntv_verse ON nave_topic_verses (verse_id);


-- ============================================================
-- 5. HERMENEUTICS (maps to PassageClassification in hermeneutics.py)
-- ============================================================

-- One classification per chapter
CREATE TABLE passage_classifications (
    id                  SERIAL       PRIMARY KEY,
    chapter_id          INTEGER      NOT NULL REFERENCES chapters(id) UNIQUE,
    genre               VARCHAR(40)  NOT NULL,
    genre_confidence    REAL         NOT NULL
                        CHECK (genre_confidence >= 0 AND genre_confidence <= 1),
    themes              TEXT[]       NOT NULL,           -- Postgres array, GIN-indexed
    teaching_type       VARCHAR(40)  NOT NULL,
    ethics_reasoning    TEXT         NOT NULL,
    classified_by       VARCHAR(80)  NOT NULL DEFAULT '',
    classified_at       TIMESTAMPTZ  NOT NULL DEFAULT now(),
    schema_version      VARCHAR(10)  NOT NULL DEFAULT '1.0'
);
CREATE INDEX idx_pc_genre    ON passage_classifications (genre);
CREATE INDEX idx_pc_teaching ON passage_classifications (teaching_type);
CREATE INDEX idx_pc_themes   ON passage_classifications USING gin (themes);

-- Ethics relevance scores (5 rows per classification, one per ETHICS subset)
CREATE TABLE passage_ethics_scores (
    id                  SERIAL       PRIMARY KEY,
    classification_id   INTEGER      NOT NULL REFERENCES passage_classifications(id) ON DELETE CASCADE,
    ethics_subset       VARCHAR(20)  NOT NULL,
    relevance_score     REAL         NOT NULL
                        CHECK (relevance_score >= 0 AND relevance_score <= 1),
    UNIQUE (classification_id, ethics_subset)
);
CREATE INDEX idx_pes_subset ON passage_ethics_scores (ethics_subset, relevance_score DESC);

-- Distilled moral principles extracted from each passage
CREATE TABLE distilled_principles (
    id                  SERIAL       PRIMARY KEY,
    classification_id   INTEGER      NOT NULL REFERENCES passage_classifications(id) ON DELETE CASCADE,
    principle_text      TEXT         NOT NULL,
    principle_order     SMALLINT     NOT NULL DEFAULT 0,
    UNIQUE (classification_id, principle_order)
);
CREATE INDEX idx_dp_classification ON distilled_principles (classification_id);
CREATE INDEX idx_dp_text_trgm      ON distilled_principles USING gin (principle_text gin_trgm_ops);

-- Per-principle ethics mapping (inherits from parent classification, can be refined)
CREATE TABLE principle_ethics_mapping (
    id                  SERIAL       PRIMARY KEY,
    principle_id        INTEGER      NOT NULL REFERENCES distilled_principles(id) ON DELETE CASCADE,
    ethics_subset       VARCHAR(20)  NOT NULL,
    relevance_score     REAL         NOT NULL
                        CHECK (relevance_score >= 0 AND relevance_score <= 1),
    UNIQUE (principle_id, ethics_subset)
);
CREATE INDEX idx_pem_subset ON principle_ethics_mapping (ethics_subset, relevance_score DESC);


-- ============================================================
-- 6. VECTOR EMBEDDINGS (pgvector)
-- ============================================================
-- Verses, chapters, Strong's entries and confession items: Qwen/Qwen3-Embedding-8B,
-- whose 4,096 dimensions src/embeddings.py truncates to the first 2,000 and
-- re-normalises (EMBEDDING_DIM in etl/config.py). 2,000 is the most an HNSW
-- index on the `vector` type accepts.
-- Principles: BAAI/bge-small-en-v1.5, 384 dimensions, so that the API can embed
-- a query on CPU (etl/11_embed_principles.py, web/api/embeddings.py).

-- Per-verse embeddings (one per verse per model)
CREATE TABLE verse_embeddings (
    id              SERIAL       PRIMARY KEY,
    verse_id        INTEGER      NOT NULL REFERENCES verses(id) ON DELETE CASCADE,
    model_name      VARCHAR(80)  NOT NULL DEFAULT 'Qwen/Qwen3-Embedding-8B',
    embedding       vector(2000) NOT NULL,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    UNIQUE (verse_id, model_name)
);
CREATE INDEX idx_verse_emb_hnsw ON verse_embeddings
    USING hnsw (embedding vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);

-- Per-chapter embeddings (the chapter's verses joined, first 2,048 characters)
CREATE TABLE chapter_embeddings (
    id              SERIAL       PRIMARY KEY,
    chapter_id      INTEGER      NOT NULL REFERENCES chapters(id) ON DELETE CASCADE,
    translation_id  SMALLINT     NOT NULL REFERENCES translations(id),
    model_name      VARCHAR(80)  NOT NULL DEFAULT 'Qwen/Qwen3-Embedding-8B',
    embedding       vector(2000) NOT NULL,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    UNIQUE (chapter_id, translation_id, model_name)
);
CREATE INDEX idx_chapter_emb_hnsw ON chapter_embeddings
    USING hnsw (embedding vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);

-- Per-principle embeddings (etl/11_embed_principles.py --reset recreates this table)
CREATE TABLE principle_embeddings (
    id              SERIAL       PRIMARY KEY,
    principle_id    INTEGER      NOT NULL REFERENCES distilled_principles(id) ON DELETE CASCADE,
    model_name      VARCHAR(80)  NOT NULL DEFAULT 'BAAI/bge-small-en-v1.5',
    embedding       vector(384)  NOT NULL,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    UNIQUE (principle_id, model_name)
);
CREATE INDEX idx_principle_emb_hnsw ON principle_embeddings
    USING hnsw (embedding vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);

-- Per-Strong's-entry embeddings (transliteration, gloss and definition)
CREATE TABLE strongs_embeddings (
    id              SERIAL       PRIMARY KEY,
    strongs_id      INTEGER      NOT NULL REFERENCES strongs_entries(id) ON DELETE CASCADE,
    model_name      VARCHAR(80)  NOT NULL DEFAULT 'Qwen/Qwen3-Embedding-8B',
    embedding       vector(2000) NOT NULL,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    UNIQUE (strongs_id, model_name)
);
CREATE INDEX idx_strongs_emb_hnsw ON strongs_embeddings
    USING hnsw (embedding vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);

-- 3D coordinates from UMAP over the verse and Strong's embeddings
-- (web/api/precompute/umap_verses.py, umap_strongs.py)
CREATE TABLE umap_verse_coords (
    verse_id    INTEGER PRIMARY KEY REFERENCES verses(id),
    x           REAL NOT NULL,
    y           REAL NOT NULL,
    z           REAL NOT NULL,
    model_name  VARCHAR(80) NOT NULL DEFAULT 'Qwen/Qwen3-Embedding-8B'
);
CREATE INDEX idx_umap_verse_model ON umap_verse_coords (model_name);

CREATE TABLE umap_strongs_coords (
    strongs_id  INTEGER PRIMARY KEY REFERENCES strongs_entries(id),
    x           REAL NOT NULL,
    y           REAL NOT NULL,
    z           REAL NOT NULL,
    model_name  VARCHAR(80) NOT NULL DEFAULT 'Qwen/Qwen3-Embedding-8B'
);
CREATE INDEX idx_umap_strongs_model ON umap_strongs_coords (model_name);


-- ============================================================
-- 7. KNOWLEDGE GRAPH
-- ============================================================

-- Universal edge table for heterogeneous graph
CREATE TABLE knowledge_edges (
    id              SERIAL       PRIMARY KEY,
    source_type     VARCHAR(20)  NOT NULL,  -- 'verse','chapter','principle','strongs','theme'
    source_id       INTEGER      NOT NULL,
    target_type     VARCHAR(20)  NOT NULL,
    target_id       INTEGER      NOT NULL,
    edge_type       VARCHAR(30)  NOT NULL,  -- 'cross_ref','shared_theme','shared_root','semantic_sim','principle_source','theme_member'
    weight          REAL         NOT NULL DEFAULT 1.0,
    metadata        JSONB,
    UNIQUE (source_type, source_id, target_type, target_id, edge_type)
);
CREATE INDEX idx_ke_source    ON knowledge_edges (source_type, source_id);
CREATE INDEX idx_ke_target    ON knowledge_edges (target_type, target_id);
CREATE INDEX idx_ke_edge_type ON knowledge_edges (edge_type);
CREATE INDEX idx_ke_weight    ON knowledge_edges (weight DESC);

-- Canonical theme identifiers (for graph node reference).
-- src/knowledge_graph.py fills theme_name from nave_topics.topic, so it is as wide.
CREATE TABLE theme_nodes (
    id              SERIAL       PRIMARY KEY,
    theme_name      VARCHAR(120) NOT NULL UNIQUE,
    description     TEXT
);


-- ============================================================
-- 8. USEFUL VIEWS
-- ============================================================

-- Denormalized verse view for common queries
CREATE OR REPLACE VIEW v_verses AS
SELECT
    v.id AS verse_id,
    b.name AS book_name,
    b.abbreviation AS book_abbrev,
    b.testament,
    ch.chapter_number,
    v.verse_number,
    t.abbreviation AS translation,
    t.language,
    v.text
FROM verses v
JOIN chapters ch ON ch.id = v.chapter_id
JOIN books b ON b.id = ch.book_id
JOIN translations t ON t.id = v.translation_id;

-- Denormalized classification view
CREATE OR REPLACE VIEW v_classifications AS
SELECT
    pc.id AS classification_id,
    b.name AS book_name,
    ch.chapter_number,
    pc.genre,
    pc.genre_confidence,
    pc.themes,
    pc.teaching_type,
    pc.classified_by
FROM passage_classifications pc
JOIN chapters ch ON ch.id = pc.chapter_id
JOIN books b ON b.id = ch.book_id;

-- Principles with source context
CREATE OR REPLACE VIEW v_principles AS
SELECT
    dp.id AS principle_id,
    dp.principle_text,
    dp.principle_order,
    b.name AS book_name,
    ch.chapter_number,
    pc.genre,
    pc.themes,
    pc.teaching_type
FROM distilled_principles dp
JOIN passage_classifications pc ON pc.id = dp.classification_id
JOIN chapters ch ON ch.id = pc.chapter_id
JOIN books b ON b.id = ch.book_id;

-- Word alignment with Strong's definitions
CREATE OR REPLACE VIEW v_interlinear AS
SELECT
    wa.id AS alignment_id,
    vv.book_name,
    vv.chapter_number,
    vv.verse_number,
    wa.word_position,
    wa.original_word,
    wa.transliteration,
    wa.english_gloss,
    wa.morphology_code,
    se.strongs_number,
    se.root_definition,
    se.part_of_speech
FROM word_alignments wa
JOIN v_verses vv ON vv.verse_id = wa.verse_id
LEFT JOIN strongs_entries se ON se.strongs_number = wa.strongs_number;


-- ============================================================
-- 9. CONFESSIONS & CREEDS
-- ============================================================
-- etl/10_load_confessions.py creates the same tables and views with
-- IF NOT EXISTS, then empties and reloads them.

-- The confessional documents themselves
CREATE TABLE confessions (
    id              SMALLSERIAL  PRIMARY KEY,
    name            VARCHAR(120) NOT NULL UNIQUE,
    abbreviation    VARCHAR(10)  NOT NULL UNIQUE,    -- HC, WCF, WLC, WSC, BC, CD
    confession_type VARCHAR(20)  NOT NULL,            -- 'catechism', 'confession', 'canon', 'creed'
    tradition       VARCHAR(30)  NOT NULL,            -- 'reformed', 'presbyterian', 'ecumenical'
    year            SMALLINT     NOT NULL,
    authors         TEXT,
    original_language VARCHAR(10),
    source_url      TEXT,
    source_repo     VARCHAR(80),                      -- 'Creeds.json' or 'compendium'
    loaded_at       TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Individual items within a confession (questions, articles, sections)
-- Self-referencing parent_id handles arbitrary nesting:
--   WCF: chapter → section, Dort: head → article, catechisms: flat
CREATE TABLE confession_items (
    id                  SERIAL       PRIMARY KEY,
    confession_id       SMALLINT     NOT NULL REFERENCES confessions(id) ON DELETE CASCADE,
    parent_id           INTEGER      REFERENCES confession_items(id) ON DELETE CASCADE,
    item_number         SMALLINT     NOT NULL,
    item_type           VARCHAR(20)  NOT NULL,        -- 'question','article','chapter','section','head'
    title               TEXT,                          -- chapter/article titles (nullable)
    question_text       TEXT,                          -- catechisms only: the question
    answer_text         TEXT,                          -- catechisms: answer; confessions: body text
    answer_with_proofs  TEXT,                          -- text with [1] [a] proof markers
    sort_order          SMALLINT     NOT NULL DEFAULT 0
);
CREATE INDEX idx_ci_confession ON confession_items (confession_id);
CREATE INDEX idx_ci_parent     ON confession_items (parent_id);
CREATE INDEX idx_ci_type       ON confession_items (item_type);
CREATE INDEX idx_ci_text_trgm  ON confession_items USING gin (answer_text gin_trgm_ops);

-- Proof-text links: confession item → verse (one row per verse, ranges expanded)
CREATE TABLE confession_proof_texts (
    id              SERIAL       PRIMARY KEY,
    item_id         INTEGER      NOT NULL REFERENCES confession_items(id) ON DELETE CASCADE,
    verse_id        INTEGER      REFERENCES verses(id),        -- NULL if verse not resolved
    proof_group     VARCHAR(5)   NOT NULL,                      -- 'a','b','1','2' — footnote marker
    osis_ref        TEXT         NOT NULL                        -- original ref string for provenance
);
CREATE INDEX idx_cpt_item      ON confession_proof_texts (item_id);
CREATE INDEX idx_cpt_verse     ON confession_proof_texts (verse_id);
CREATE INDEX idx_cpt_group     ON confession_proof_texts (proof_group);

-- Confession-item embeddings, compared with verse_embeddings by
-- GET /api/confessions/proof-analysis/{verse_id}?item_id=N. No script in this
-- repository fills this table; without rows that comparison returns null.
CREATE TABLE confession_item_embeddings (
    id                  SERIAL       PRIMARY KEY,
    confession_item_id  INTEGER      NOT NULL REFERENCES confession_items(id) ON DELETE CASCADE,
    model_name          VARCHAR(80)  NOT NULL DEFAULT 'Qwen/Qwen3-Embedding-8B',
    embedding           vector(2000) NOT NULL,
    created_at          TIMESTAMPTZ  NOT NULL DEFAULT now(),
    UNIQUE (confession_item_id, model_name)
);

-- Denormalized view: confession items with parent context
CREATE OR REPLACE VIEW v_confession_items AS
SELECT
    ci.id AS item_id,
    c.name AS confession_name,
    c.abbreviation AS confession_abbrev,
    c.confession_type,
    ci.item_type,
    ci.item_number,
    ci.title,
    ci.question_text,
    ci.answer_text,
    p.item_number AS parent_number,
    p.title AS parent_title,
    p.item_type AS parent_type
FROM confession_items ci
JOIN confessions c ON c.id = ci.confession_id
LEFT JOIN confession_items p ON p.id = ci.parent_id;

-- Denormalized view: proof texts with verse and confession context
CREATE OR REPLACE VIEW v_confession_proof_texts AS
SELECT
    cpt.id AS proof_id,
    c.abbreviation AS confession_abbrev,
    ci.item_type,
    ci.item_number,
    ci.title AS item_title,
    cpt.proof_group,
    cpt.osis_ref,
    vv.book_name,
    vv.chapter_number,
    vv.verse_number,
    vv.text AS verse_text
FROM confession_proof_texts cpt
JOIN confession_items ci ON ci.id = cpt.item_id
JOIN confessions c ON c.id = ci.confession_id
LEFT JOIN v_verses vv ON vv.verse_id = cpt.verse_id;
