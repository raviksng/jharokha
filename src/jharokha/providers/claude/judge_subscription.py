"""Mac spike: Claude Code 1.0.72 offers --strict-mcp-config and --mcp-config,
but lacks --tools "", --setting-sources "" and --no-session-persistence.
A denylist cannot prove isolation. Never invoke this binary to judge.
"""


def judge(*args, **kwargs):
    raise PermissionError("Subscription isolation unverified")
