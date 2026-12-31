"""Tests for app/utils/worktree.py — the guard on the main checkout's database."""

import pytest

from app.utils.worktree import shares_main_database

pytestmark = pytest.mark.unit


@pytest.mark.parametrize(
    ("git_entry", "app_env", "worktree_db", "expected"),
    [
        ("file", "development", "shared", True),
        ("file", "development", None, True),
        ("file", "development", "own", False),
        ("file", "test", "shared", False),
        ("dir", "development", None, False),
        (None, "development", None, False),
    ],
)
def test_shares_main_database(tmp_path, git_entry, app_env, worktree_db, expected):
    if git_entry == "file":
        (tmp_path / ".git").write_text("gitdir: elsewhere")
    elif git_entry == "dir":
        (tmp_path / ".git").mkdir()
    assert shares_main_database(tmp_path, app_env, worktree_db) is expected
