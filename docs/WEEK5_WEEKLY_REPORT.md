# Week 5 Weekly Report — Cybersecurity Review and Improvements

## 1. What Was Researched

This week focused on web-application and cloud security. The review covered
secure Django production settings, server-side input validation, API abuse
prevention, privacy-safe logging, HTTP response security headers, AWS identity
and access management, private database networking, encrypted storage and
secure secret handling.

## 2. What Was Built

The following security controls were implemented:

1. Production-safe Django settings with environment-controlled DEBUG and
   SECRET_KEY values.
2. Burst and daily throttling for the Amazon Bedrock Skill Gap Analysis
   endpoint.
3. Server-side text validation, request-size limits and duplicate-skill
   prevention.
4. Read-only API access for generated recommendations.
5. Privacy-aware production logging and secure HTTP response headers.
6. Nginx and Django request-body limits.
7. AWS least-privilege, networking, encryption and secret-storage review.

## 3. Key Technical Decisions

- HTTPS-only settings remain disabled until a valid TLS certificate and domain
  are available.
- Amazon Bedrock requests are rate-limited because they are cost-sensitive.
- All user input is validated by Django REST Framework even when frontend
  validation exists.
- Generated recommendations cannot be directly created or modified by clients.
- RDS remains private and accessible only from the EC2 application security
  group.
- AWS access continues to use the EC2 IAM role instead of static access keys.

## 4. Challenges Encountered

- Throttle counters persisted between automated tests through Django's cache.
- The first throttle test patched a class attribute that did not exist.
- Dynamic career-input validation initially returned non-field errors.
- HTTPS settings were duplicated and one group could overwrite another.
- Production deployment was delayed by insufficient EC2 capacity in the
  selected Availability Zone.

## 5. Solutions Attempted and Applied

- The throttle cache is cleared before and after endpoint tests.
- The throttle test patches get_rate() rather than a missing rate attribute.
- Career-input length validation was moved to validate_content().
- HTTPS configuration was consolidated into one environment-driven block.
- Local verification and documentation continued while waiting for EC2
  capacity.

## 6. Guidance Needed

- Confirmation of when HTTPS and a permanent domain should be introduced.
- Confirmation of whether authentication and per-user data ownership should be
  implemented before the final demonstration or retained as documented future
  work.

## 7. Evidence

- Automated backend test results
- Django deployment-check results
- Frontend dependency-audit results
- Security response-header tests
- Input-validation and throttling tests
- AWS security configuration review
- Git commit history
- Week 5 security review document
