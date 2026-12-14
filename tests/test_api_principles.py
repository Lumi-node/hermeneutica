"""/api/explore/principles: search by meaning when vectors exist, trigram match otherwise.

The route must answer on a database that has no principle vectors, or no
principle_embeddings table at all, without loading the embedding model.
"""

import pytest

HAS_VECTORS = "SELECT 1 FROM principle_embeddings WHERE model_name"
BY_MEANING = "FROM principle_embeddings pe"
BY_TRIGRAM = "similarity(dp.principle_text, $1) as sim"
ETHICS = "FROM passage_ethics_scores"


def _row(principle_id, text, sim):
    return {
        "principle_id": principle_id,
        "principle_text": text,
        "principle_order": 1,
        "classification_id": 7,
        "book_name": "Romans",
        "chapter_number": 12,
        "genre": "epistle",
        "themes": '["love", "service"]',
        "teaching_type": "exhortation",
        "sim": sim,
    }


def _no_model(monkeypatch):
    from web.api.routers import explore

    def refuse(text):
        raise AssertionError("the embedding model must not be loaded")

    monkeypatch.setattr(explore, "embed_query", refuse)


def test_trigram_when_no_vectors_and_model_not_loaded(make_client, monkeypatch):
    _no_model(monkeypatch)
    client, pool = make_client([
        (HAS_VECTORS, []),
        (BY_TRIGRAM, [_row(1, "Love your neighbour.", 0.4)]),
        (ETHICS, []),
    ])
    resp = client.get("/api/explore/principles", params={"q": "neighbour"})
    assert resp.status_code == 200, resp.text
    assert resp.headers["X-Search-Mode"] == "trigram"
    assert [r["principle_id"] for r in resp.json()] == [1]
    assert not any(BY_MEANING in " ".join(q.split()) for q, _ in pool.calls)


def test_trigram_when_table_is_missing(make_client, monkeypatch):
    _no_model(monkeypatch)

    def missing(args):
        raise RuntimeError('relation "principle_embeddings" does not exist')

    client, _ = make_client([
        (HAS_VECTORS, missing),
        (BY_TRIGRAM, [_row(2, "Bless those who persecute you.", 0.3)]),
        (ETHICS, []),
    ])
    resp = client.get("/api/explore/principles", params={"q": "persecute"})
    assert resp.status_code == 200, resp.text
    assert resp.headers["X-Search-Mode"] == "trigram"
    assert [r["principle_id"] for r in resp.json()] == [2]


def test_trigram_when_embedding_fails(make_client, monkeypatch):
    from web.api.routers import explore

    def broken(text):
        raise OSError("model download failed")

    monkeypatch.setattr(explore, "embed_query", broken)
    client, _ = make_client([
        (HAS_VECTORS, [{"?column?": 1}]),
        (BY_TRIGRAM, [_row(3, "Overcome evil with good.", 0.2)]),
        (ETHICS, []),
    ])
    resp = client.get("/api/explore/principles", params={"q": "evil"})
    assert resp.status_code == 200, resp.text
    assert resp.headers["X-Search-Mode"] == "trigram"
    assert [r["principle_id"] for r in resp.json()] == [3]


def test_meaning_when_vectors_exist(make_client, monkeypatch):
    from web.api.routers import explore

    monkeypatch.setattr(explore, "embed_query", lambda text: [0.0] * 384)
    client, pool = make_client([
        (HAS_VECTORS, [{"?column?": 1}]),
        (BY_MEANING, [_row(4, "Serve one another in love.", 0.81)]),
        (ETHICS, [{"classification_id": 7, "ethics_subset": "virtue", "relevance_score": 0.9}]),
    ])
    resp = client.get("/api/explore/principles", params={"q": "helping people"})
    assert resp.status_code == 200, resp.text
    assert resp.headers["X-Search-Mode"] == "meaning"
    (hit,) = resp.json()
    assert hit["principle_id"] == 4
    assert hit["similarity"] == pytest.approx(0.81)
    assert hit["themes"] == ["love", "service"]
    assert hit["ethics_scores"] == {"virtue": 0.9}
    assert not any(BY_TRIGRAM in " ".join(q.split()) for q, _ in pool.calls)
