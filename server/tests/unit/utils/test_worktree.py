"""Tests for app/utils/worktree.py — the guard on the main checkout's database."""

import pytest

from app.utils.worktree import migration_refusal

pytestmark = pytest.mark.unit

OWN = "WORKTREE_DB=own\nPOSTGRES_PORT=4916\n"
SHARED = "WORKTREE_DB=shared\nPOSTGRES_PORT=4906\n"


def make_checkout(root, git_entry, env):
    if git_entry == "file":
        (root / ".git").write_text("gitdir: elsewhere")
    elif git_entry == "dir":
        (root / ".git").mkdir()
    (root / "server").mkdir()
    if env is not None:
        (root / "server" / ".env.development").write_text(env)


@pytest.mark.parametrize(
    ("git_entry", "env", "port"),
    [
        ("file", OWN, 4916),
        ("dir", SHARED, 4906),
        (None, None, 5432),
    ],
)
def test_migration_allowed(tmp_path, git_entry, env, port):
    make_checkout(tmp_path, git_entry, env)
    assert migration_refusal(tmp_path, port) is None


@pytest.mark.parametrize("env", [SHARED, "POSTGRES_PORT=4906\n", None])
def test_light_worktree_refused(tmp_path, env):
    make_checkout(tmp_path, "file", env)
    assert "make worktree-init" in migration_refusal(tmp_path, 4906)


def test_promoted_worktree_refused_on_another_port(tmp_path):
    """Main's port reaches a promoted worktree through the shell or a copied .env.test."""
    make_checkout(tmp_path, "file", OWN)
    refusal = migration_refusal(tmp_path, 4906)
    assert "4906" in refusal
    assert "4916" in refusal


@pytest.mark.parametrize("gitdir", ["../git-dir", "{root}/git-dir"])
@pytest.mark.parametrize("linked", [True, False])
def test_only_a_linked_worktree_is_refused(tmp_path, gitdir, linked):
    """A submodule's `.git` is a file too, but it is a main checkout."""
    checkout = tmp_path / "checkout"
    checkout.mkdir()
    make_checkout(checkout, None, SHARED)
    (checkout / ".git").write_text(f"gitdir: {gitdir.format(root=tmp_path)}\n")
    (tmp_path / "git-dir").mkdir()
    if linked:
        (tmp_path / "git-dir" / "commondir").write_text("../..\n")
    assert (migration_refusal(checkout, 4906) is not None) == linked
