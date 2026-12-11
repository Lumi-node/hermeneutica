#!/usr/bin/env python3
"""README figures for Hermeneutica. Run: python3 docs/assets/figures/src/figures.py

Writes <name>-light.svg and <name>-dark.svg into docs/assets/figures/.
The numbers in the figure come from the code and the live database:
  - 31,102 verses, 28-byte records: web/api/precompute/umap_verses.py, export_bulk.py
  - 2,000 of 4,096 dimensions: etl/config.py, src/embeddings.py
  - 5 edge types, 549,440 edges: src/knowledge_graph.py, GET /api/graph/stats
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from figkit import Fig  # noqa: E402

OUT = Path(__file__).resolve().parent.parent


def pipeline() -> Fig:
    """How a verse becomes a point, and where the overlays come from."""
    f = Fig(
        800, 336,
        "The Hermeneutica pipeline. Each of the 31,102 King James verses is embedded by "
        "Qwen3-Embedding-8B into 2,000 numbers, reduced by UMAP to three coordinates and "
        "written to a bulk file that the browser draws as one point per verse. Separately, "
        "cross-references, topics and Hebrew and Greek lexicon data are loaded into "
        "PostgreSQL and joined into a knowledge graph of 549,440 edges of five types, "
        "which a FastAPI service queries when a reader clicks a verse.",
    )
    w, h, gap = 142, 72, 26
    xs = [24 + i * (w + gap) for i in range(4)]
    y1, y2 = 40, 214
    bx = xs[3] + w + gap
    bw = 800 - 24 - bx

    f.tag(24, 24, "The map: where each verse is placed")
    f.box(xs[0], y1, w, h, "KJV verse", "31,102 in all", id="verse")
    f.box(xs[1], y1, w, h, "Embed", "Qwen3-Embedding-8B\n2,000 numbers", kind="accent", id="embed")
    f.box(xs[2], y1, w, h, "UMAP", "down to x, y, z", id="umap")
    f.box(xs[3], y1, w, h, "Bulk file", "28 bytes a verse", id="bulk")

    f.tag(24, y2 - 16, "The overlays: what each point links to")
    f.box(xs[0], y2, w, h, "Reference data", "cross-references,\ntopics, lexicon", id="ref")
    f.box(xs[1], y2, w, h, "PostgreSQL", "with pgvector, via etl/", id="db")
    f.box(xs[2], y2, w, h, "Knowledge graph", "549,440 edges\nof 5 types", id="graph")
    f.box(xs[3], y2, w, h, "FastAPI", "queried on click", id="api")

    f.box(bx, y1, bw, y2 + h - y1, "Browser", "one point per verse", id="browser")

    span = y2 + h - y1
    f.link("verse", "embed")
    f.link("embed", "umap")
    f.link("umap", "bulk")
    f.link("bulk", "browser", b_at=(h / 2) / span)
    f.link("ref", "db")
    f.link("db", "graph")
    f.link("graph", "api")
    f.link("api", "browser", b_at=(y2 - y1 + h / 2) / span)
    f.link("embed", "graph", "similarity edges", a_side="b", b_side="t", b_at=0.3, dashed=True)

    f.text(24, 322, "Position comes from the verse text alone. Cross-references, topics and "
           "words are laid over the map, not used to place it.", "say")
    return f


if __name__ == "__main__":
    for name, fn in [("pipeline", pipeline)]:
        print(fn().save(OUT / name))
