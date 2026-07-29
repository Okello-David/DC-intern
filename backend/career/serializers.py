"""API serializers and server-side input validation."""

import unicodedata

from rest_framework import serializers

from .models import CareerInput, Recommendation, Skill, StudentProfile


ALLOWED_MULTILINE_CONTROLS = {"\n", "\r", "\t"}


def clean_user_text(
    value,
    *,
    field_label,
    min_length=1,
    max_length=None,
    allow_newlines=True,
):
    """Trim and validate text submitted by a user."""

    cleaned = value.strip()

    if not cleaned:
        raise serializers.ValidationError(
            f"{field_label} cannot be empty."
        )

    if len(cleaned) < min_length:
        raise serializers.ValidationError(
            f"{field_label} must contain at least {min_length} characters."
        )

    if max_length is not None and len(cleaned) > max_length:
        raise serializers.ValidationError(
            f"{field_label} cannot exceed {max_length} characters."
        )

    for character in cleaned:
        if unicodedata.category(character) != "Cc":
            continue

        if allow_newlines and character in ALLOWED_MULTILINE_CONTROLS:
            continue

        raise serializers.ValidationError(
            f"{field_label} contains an unsupported control character."
        )

    return cleaned


class StudentProfileSerializer(serializers.ModelSerializer):
    full_name = serializers.CharField(
        min_length=2,
        max_length=100,
        trim_whitespace=True,
    )
    career_interest = serializers.CharField(
        min_length=2,
        max_length=120,
        trim_whitespace=True,
    )
    internship_goal = serializers.CharField(
        min_length=5,
        max_length=1000,
        trim_whitespace=True,
    )

    class Meta:
        model = StudentProfile
        fields = [
            "id",
            "full_name",
            "field_of_study",
            "year_of_study",
            "career_interest",
            "internship_goal",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "created_at", "updated_at"]

    def validate_full_name(self, value):
        return clean_user_text(
            value,
            field_label="Full name",
            min_length=2,
            max_length=100,
            allow_newlines=False,
        )

    def validate_career_interest(self, value):
        return clean_user_text(
            value,
            field_label="Career interest",
            min_length=2,
            max_length=120,
            allow_newlines=False,
        )

    def validate_internship_goal(self, value):
        return clean_user_text(
            value,
            field_label="Internship goal",
            min_length=5,
            max_length=1000,
            allow_newlines=True,
        )


class SkillSerializer(serializers.ModelSerializer):
    name = serializers.CharField(
        min_length=1,
        max_length=100,
        trim_whitespace=True,
    )
    evidence = serializers.CharField(
        required=False,
        allow_blank=True,
        max_length=1000,
        trim_whitespace=True,
    )

    class Meta:
        model = Skill
        fields = [
            "id",
            "student_profile",
            "name",
            "category",
            "confidence_level",
            "evidence",
            "created_at",
        ]
        read_only_fields = ["id", "created_at"]

    def validate_name(self, value):
        return clean_user_text(
            value,
            field_label="Skill name",
            min_length=1,
            max_length=100,
            allow_newlines=False,
        )

    def validate_evidence(self, value):
        if not value.strip():
            return ""

        return clean_user_text(
            value,
            field_label="Skill evidence",
            min_length=1,
            max_length=1000,
            allow_newlines=True,
        )

    def validate(self, attrs):
        profile = attrs.get(
            "student_profile",
            getattr(self.instance, "student_profile", None),
        )
        name = attrs.get(
            "name",
            getattr(self.instance, "name", ""),
        )

        if profile and name:
            duplicate_query = Skill.objects.filter(
                student_profile=profile,
                name__iexact=name.strip(),
            )

            if self.instance is not None:
                duplicate_query = duplicate_query.exclude(
                    pk=self.instance.pk
                )

            if duplicate_query.exists():
                raise serializers.ValidationError({
                    "name": (
                        "This skill has already been added to the "
                        "selected student profile."
                    )
                })

        return attrs


class CareerInputSerializer(serializers.ModelSerializer):
    content = serializers.CharField(
        min_length=5,
        max_length=12000,
        trim_whitespace=True,
    )

    class Meta:
        model = CareerInput
        fields = [
            "id",
            "student_profile",
            "input_type",
            "content",
            "created_at",
        ]
        read_only_fields = ["id", "created_at"]

    def validate_content(self, value):
        input_type = self.initial_data.get("input_type")

        if not input_type and self.instance is not None:
            input_type = self.instance.input_type

        limits = {
            CareerInput.InputType.RESUME_TEXT: 12000,
            CareerInput.InputType.CAREER_GOAL: 2000,
            CareerInput.InputType.INTERNSHIP_GOAL: 2000,
        }

        maximum = limits.get(input_type, 2000)

        return clean_user_text(
            value,
            field_label="Career input",
            min_length=5,
            max_length=maximum,
            allow_newlines=True,
        )

class RecommendationSerializer(serializers.ModelSerializer):
    """Recommendations are generated by the backend, not client-written."""

    class Meta:
        model = Recommendation
        fields = [
            "id",
            "student_profile",
            "recommendation_type",
            "content",
            "created_at",
        ]
        read_only_fields = [
            "id",
            "student_profile",
            "recommendation_type",
            "content",
            "created_at",
        ]
