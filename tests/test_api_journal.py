"""/api/journal/training-composition reads training/datasets/ and needs no database."""

import json


def test_training_composition_without_datasets(make_client, monkeypatch, tmp_path):
    from web.api.routers import journal

    monkeypatch.setattr(journal, "_PROJECT_ROOT", tmp_path)
    client, _ = make_client([])
    resp = client.get("/api/journal/training-composition")
    assert resp.status_code == 200, resp.text
    assert resp.json() == []


def test_training_composition_counts_categories(make_client, monkeypatch, tmp_path):
    from web.api.routers import journal

    datasets = tmp_path / "training" / "datasets"
    datasets.mkdir(parents=True)
    rows = [
        {"messages": [{"role": "system", "content": "Respond thoughtfully."}]},
        {"messages": [{"role": "system", "content": "You are a hermeneutics scholar."}]},
        {"messages": [{"role": "system", "content": "x"}, {"role": "user", "content": "Answer (0 or 1)"}]},
        {"messages": [{"role": "system", "content": "Explain the concept."}]},
    ]
    (datasets / "train_v3.jsonl").write_text("\n".join(json.dumps(r) for r in rows) + "\n")

    monkeypatch.setattr(journal, "_PROJECT_ROOT", tmp_path)
    client, _ = make_client([])
    resp = client.get("/api/journal/training-composition")
    assert resp.status_code == 200, resp.text
    (v3,) = resp.json()
    assert v3["version"] == "v3"
    assert v3["total"] == 4
    assert {k: c["count"] for k, c in v3["categories"].items()} == {
        "behavioral": 1, "classification": 1, "analysis": 1, "concept": 1,
    }
