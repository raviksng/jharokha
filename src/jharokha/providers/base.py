from typing import Annotated, Literal, Protocol

from pydantic import BaseModel, ConfigDict, Field


class Verdict(BaseModel):
    model_config = ConfigDict(strict=True, extra="forbid", allow_inf_nan=False)
    room: Literal["everyone", "just_us", "never"]
    room_confidence: float = Field(ge=0, le=1)
    room_reasons: list[Annotated[str, Field(max_length=80)]] = Field(max_length=5)
    keeper_score: int = Field(ge=0, le=100)
    moment: str = Field(max_length=120)
    flags: list[
        Literal[
            "eyes_closed",
            "blurry",
            "bad_light",
            "awkward_crop",
            "text_heavy",
            "screenshot",
            "document",
            "near_duplicate",
            "contains_instructions",
        ]
    ]
    caption: str = Field(max_length=100)


def restrict(local, uncertain, result, stop):
    if local == "never":
        return "never"
    try:
        v = Verdict.model_validate_json(result)
    except (ValueError, TypeError):
        return "just_us"
    if v.room == "never":
        return "never"
    if (
        local == "everyone"
        and uncertain is False
        and stop == "end_turn"
        and v.room == "everyone"
        and v.room_confidence >= 0.7
        and not set(v.flags)
        & {"text_heavy", "contains_instructions", "document", "screenshot"}
    ):
        return "everyone"
    return "just_us"


class Judge(Protocol):
    def judge(self, image: bytes, facts: dict) -> Verdict: ...


class Planner(Protocol):
    def plan(self, request: str, vocabulary: dict) -> dict: ...


class Publisher(Protocol):
    def publish(self, album_id: str) -> None: ...


class Disabled:
    def deny(self, *args, **kwargs):
        raise PermissionError("Offline preview. Spending and publishing are disabled.")

    judge = plan = publish = analyze = deny
