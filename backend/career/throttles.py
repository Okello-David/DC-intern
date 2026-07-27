"""Rate limits for expensive or abuse-sensitive API operations."""

from rest_framework.throttling import UserRateThrottle


class SkillGapBurstThrottle(UserRateThrottle):
    """Prevent many AI requests within a short period."""

    scope = "skill_gap_burst"


class SkillGapDailyThrottle(UserRateThrottle):
    """Limit the total daily AI usage per user or client IP."""

    scope = "skill_gap_daily"
