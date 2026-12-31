"""Whether this checkout is a git worktree that uses the main checkout's database."""

from pathlib import Path


def shares_main_database(repo_root: Path, app_env: str, worktree_db: str | None) -> bool:
    """Tell whether a migration here would change the main checkout's database.

    Git leaves a `.git` file in a linked worktree, a directory in the main
    checkout, and a container has neither. Development only: the test suite
    migrates its own container.

    Args:
        repo_root: The root of the repository.
        app_env: The running environment (APP_ENV).
        worktree_db: WORKTREE_DB from the env file. `make worktree-init` writes `own`;
            anything else counts as shared.

    Returns:
        bool: True if the database belongs to the main checkout
    """
    return app_env == "development" and (repo_root / ".git").is_file() and worktree_db != "own"
