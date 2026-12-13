"""教材导入成功对账、坏文件不写脏数据、撤销后学生读不到。"""

from __future__ import annotations

from httpx import AsyncClient

from tests.helpers import API, admin_login, auth_headers, login


CSV_OK = "en,zh\npytestimportapple,导入苹果\npytestimportbook,导入书\n"


async def test_import_preview_commit_visible_to_student_then_undo(
    client: AsyncClient,
) -> None:
    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    title = "pytest-import-book"

    preview = await client.post(
        f"{API}/admin/books/import/preview",
        headers=headers,
        data={"format": "csv", "text": CSV_OK},
    )
    assert preview.status_code == 200, preview.text
    body = preview.json()
    assert body["entry_count"] == 2
    assert body["unit_count"] >= 1

    commit = await client.post(
        f"{API}/admin/books/import/commit",
        headers=headers,
        data={
            "format": "csv",
            "destination": "new_book",
            "strategy": "overwrite_units",
            "target": "split_units",
            "book_title": title,
            "series": "验收",
            "fill_examples": "false",
            "text": CSV_OK,
        },
    )
    assert commit.status_code == 200, commit.text
    result = commit.json()
    assert result["book_title"] == title
    assert result["entries_created"] == 2
    assert result["batch_id"]
    book_id = result["book_id"]

    student = await login(client, "1001")
    books = await client.get(f"{API}/books", headers=auth_headers(student["access_token"]))
    imported = next(row for row in books.json() if row["id"] == book_id)
    ens = {entry["en"] for unit in imported["units"] for entry in unit["entries"]}
    assert "pytestimportapple" in ens
    assert "pytestimportbook" in ens

    undo = await client.post(
        f"{API}/admin/books/import/batches/{result['batch_id']}/undo",
        headers=headers,
    )
    assert undo.status_code == 200, undo.text
    assert undo.json()["undone_at"]

    books_after = await client.get(
        f"{API}/books", headers=auth_headers(student["access_token"])
    )
    leftover = [row for row in books_after.json() if row["id"] == book_id]
    if leftover:
        ens_after = {
            entry["en"] for unit in leftover[0]["units"] for entry in unit["entries"]
        }
        assert "pytestimportapple" not in ens_after
        assert "pytestimportbook" not in ens_after
    else:
        assert all(row["title"] != title for row in books_after.json())


async def test_import_empty_payload_does_not_create_book(client: AsyncClient) -> None:
    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    before = await client.get(f"{API}/admin/books", headers=headers)
    titles_before = {row["title"] for row in before.json()}

    preview = await client.post(
        f"{API}/admin/books/import/preview",
        headers=headers,
        data={"format": "csv", "text": ""},
    )
    assert preview.status_code == 400, preview.text

    commit = await client.post(
        f"{API}/admin/books/import/commit",
        headers=headers,
        data={
            "format": "csv",
            "destination": "new_book",
            "book_title": "pytest-should-not-exist",
            "text": "",
            "fill_examples": "false",
        },
    )
    assert commit.status_code == 400, commit.text

    after = await client.get(f"{API}/admin/books", headers=headers)
    titles_after = {row["title"] for row in after.json()}
    assert titles_after == titles_before
    assert "pytest-should-not-exist" not in titles_after


async def test_import_unreadable_file_does_not_write_dirty_entries(
    client: AsyncClient,
) -> None:
    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    before = await client.get(f"{API}/admin/books", headers=headers)
    count_before = len(before.json())

    commit = await client.post(
        f"{API}/admin/books/import/commit",
        headers=headers,
        data={
            "format": "csv",
            "destination": "new_book",
            "book_title": "pytest-dirty-import",
            "fill_examples": "false",
        },
        files={"file": ("bad.csv", b"\xff\xfe\x00not-a-word-list", "text/csv")},
    )
    assert commit.status_code == 400, commit.text

    after = await client.get(f"{API}/admin/books", headers=headers)
    assert len(after.json()) == count_before
    assert all(row["title"] != "pytest-dirty-import" for row in after.json())


async def test_student_cannot_import_books(client: AsyncClient) -> None:
    student = await login(client, "1001")
    resp = await client.post(
        f"{API}/admin/books/import/commit",
        headers=auth_headers(student["access_token"]),
        data={"format": "csv", "text": CSV_OK, "book_title": "student-import"},
    )
    assert resp.status_code == 403, resp.text
