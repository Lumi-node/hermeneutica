"""/api/hermeneutics/chapter/{id} and /api/hermeneutics/by-ref/{book}/{chapter}.

The rows below have the types asyncpg returns for the columns in
sql/schema.sql: `classified_at` is TIMESTAMPTZ, so it arrives as a
timezone-aware datetime.
"""

from datetime import datetime, timezone

CLASSIFIED_AT = datetime(2026, 4, 2, 18, 30, 5, tzinfo=timezone.utc)

ROMANS_12 = [
    ("FROM chapters ch JOIN books b", [{"id": 1058}]),
    ("FROM passage_classifications", [{
        "id": 210,
        "chapter_id": 1058,
        "genre": "prophetic_oracle",
        "genre_confidence": 0.85,
        "themes": ["Love", "Humility", "Community"],
        "teaching_type": "explicit_command",
        "classified_by": "claude-opus-4-20250514",
        "classified_at": CLASSIFIED_AT,
    }]),
    ("FROM books b JOIN chapters ch", [{"name": "Romans", "chapter_number": 12}]),
    ("FROM passage_ethics_scores", [
        {"ethics_subset": "virtue", "relevance_score": 0.8999999761581421},
        {"ethics_subset": "justice", "relevance_score": 0.699999988079071},
    ]),
    ("FROM distilled_principles", [
        {"id": 901, "principle_text": "Overcome evil with good", "principle_order": 0},
        {"id": 902, "principle_text": "Do not think of yourself more highly than you ought", "principle_order": 1},
    ]),
]


def test_by_ref_returns_classification(make_client):
    client, pool = make_client(ROMANS_12)
    resp = client.get("/api/hermeneutics/by-ref/Romans/12")
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert body["book_name"] == "Romans"
    assert body["chapter_number"] == 12
    assert body["genre"] == "prophetic_oracle"
    assert [p["principle_text"] for p in body["principles"]] == [
        "Overcome evil with good",
        "Do not think of yourself more highly than you ought",
    ]
    assert {s["ethics_subset"] for s in body["ethics_scores"]} == {"virtue", "justice"}
    assert body["classified_by"] == "claude-opus-4-20250514"
    assert datetime.fromisoformat(body["classified_at"]) == CLASSIFIED_AT
    # The book name and chapter number from the path reach the first query.
    assert pool.calls[0][1] == ("Romans", 12)


def test_chapter_route_returns_classification(make_client):
    client, _ = make_client(ROMANS_12[1:])
    resp = client.get("/api/hermeneutics/chapter/1058")
    assert resp.status_code == 200, resp.text
    assert resp.json()["chapter_id"] == 1058


def test_unclassified_chapter_is_404(make_client):
    client, _ = make_client([
        ("FROM chapters ch JOIN books b", [{"id": 1}]),
        ("FROM passage_classifications", []),
    ])
    resp = client.get("/api/hermeneutics/by-ref/Genesis/1")
    assert resp.status_code == 404
    assert resp.json() == {"detail": "Classification not found"}


def test_unknown_chapter_is_404(make_client):
    client, _ = make_client([("FROM chapters ch JOIN books b", [])])
    resp = client.get("/api/hermeneutics/by-ref/Nobook/1")
    assert resp.status_code == 404
    assert resp.json() == {"detail": "Chapter not found"}
