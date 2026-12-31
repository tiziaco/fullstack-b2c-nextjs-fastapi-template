"""Keeps a git worktree's migrations off the main checkout's database."""

from pathlib import Path

from dotenv import dotenv_values


def migration_refusal(repo_root: Path, port: int) -> str | None:
    """Tell why a migration must not run here, if it must not.

    A linked worktree may migrate only its own database. Git leaves a `.git`
    file in one, a directory in the main checkout, and a container has neither.

    Reads the worktree's env file and not the environment: a shell that sourced
    main's variables, or a `.env.test` copied from main, carries main's port.

    Args:
        repo_root: The root of the repository.
        port: The port the migration would connect to.

    Returns:
        str | None: The message to stop with, or None if the migration may run
    """
    if not (repo_root / ".git").is_file():
        return None
    env = dotenv_values(repo_root / "server" / ".env.development")
    # `make worktree-init` writes `own`; anything else counts as shared.
    if env.get("WORKTREE_DB") != "own":
        return (
            "This worktree shares the main checkout's database, and a migration here would change it for every "
            "checkout. Run 'make worktree-init' first, then 'make dev-db'."
        )
    own_port = env.get("POSTGRES_PORT")
    if str(port) != own_port:
        return (
            f"This run would migrate localhost:{port}, but this worktree's database is on {own_port}. The port comes "
            "from the shell or from another env file. Use a new shell, or run it from the main checkout."
        )
    return None
