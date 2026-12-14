"""sql/schema.sql agrees with the code that writes to it.

The static tests need nothing but the files. test_schema_loads runs the whole
file on a scratch database when HERMENEUTICA_TEST_PG names a PostgreSQL server
with pgvector and pg_trgm, as a libpq connection string to its maintenance
database, for example HERMENEUTICA_TEST_PG="host=localhost user=postgres dbname=postgres".
It creates and drops a database called hermeneutica_schema_test.
"""

import ast
import os
import re

import pytest

from conftest import REPO_ROOT

SCHEMA = (REPO_ROOT / "sql" / "schema.sql").read_text()


def column_type(table, column):
    body = re.search(rf"CREATE TABLE {table} \((.*?)\n\);", SCHEMA, re.S)
    assert body, f"no CREATE TABLE {table} in sql/schema.sql"
    m = re.search(rf"^\s*{column}\s+(\S+)", body.group(1), re.M)
    assert m, f"no column {table}.{column}"
    return m.group(1)


@pytest.mark.parametrize("table", ["verse_embeddings", "strongs_embeddings", "chapter_embeddings",
                                   "confession_item_embeddings"])
def test_qwen_embedding_columns_match_embedding_dim(table):
    from etl.config import EMBEDDING_DIM  # what src/embeddings.py truncates to

    assert column_type(table, "embedding") == f"vector({EMBEDDING_DIM})"


def module_constant(path, name):
    for node in ast.parse((REPO_ROOT / path).read_text()).body:
        if isinstance(node, ast.Assign) and any(getattr(t, "id", None) == name for t in node.targets):
            return ast.literal_eval(node.value)
    raise AssertionError(f"{name} not found in {path}")


def test_principle_embedding_column_matches_query_model():
    from web.api.embeddings import EMBEDDING_DIM as API_DIM  # dimension of the query vector

    assert module_constant("etl/11_embed_principles.py", "EMBEDDING_DIM") == API_DIM
    assert column_type("principle_embeddings", "embedding") == f"vector({API_DIM})"


def test_tables_the_code_reads_exist():
    for table in ["nave_topics", "nave_topic_verses", "umap_verse_coords", "umap_strongs_coords",
                  "confession_item_embeddings"]:
        assert f"CREATE TABLE {table} (" in SCHEMA, table
    for column in ["gloss", "morphology", "extended_definition", "sub_meanings", "twot_ref"]:
        column_type("strongs_entries", column)


def test_no_expression_in_unique_constraint():
    # PostgreSQL accepts only column names in a table's UNIQUE (...) constraint.
    assert not re.search(r"UNIQUE\s*\([^)]*\(", SCHEMA)


@pytest.mark.skipif(not os.environ.get("HERMENEUTICA_TEST_PG"), reason="HERMENEUTICA_TEST_PG not set")
def test_schema_loads():
    psycopg2 = pytest.importorskip("psycopg2")
    admin = psycopg2.connect(os.environ["HERMENEUTICA_TEST_PG"])
    admin.autocommit = True
    with admin.cursor() as cur:
        cur.execute("DROP DATABASE IF EXISTS hermeneutica_schema_test")
        cur.execute("CREATE DATABASE hermeneutica_schema_test")
    try:
        conn = psycopg2.connect(os.environ["HERMENEUTICA_TEST_PG"], dbname="hermeneutica_schema_test")
        try:
            with conn.cursor() as cur:
                cur.execute(SCHEMA)  # what etl/00_init_schema.py does
                cur.execute("""
                    SELECT c.relname, format_type(a.atttypid, a.atttypmod)
                    FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid
                    WHERE a.attname = 'embedding' AND c.relkind = 'r' ORDER BY 1""")
                dims = dict(cur.fetchall())
            conn.commit()
        finally:
            conn.close()
    finally:
        with admin.cursor() as cur:
            cur.execute("DROP DATABASE IF EXISTS hermeneutica_schema_test")
        admin.close()
    assert dims == {
        "chapter_embeddings": "vector(2000)",
        "confession_item_embeddings": "vector(2000)",
        "principle_embeddings": "vector(384)",
        "strongs_embeddings": "vector(2000)",
        "verse_embeddings": "vector(2000)",
    }
