# Week 5 Cybersecurity Review

## 1. Scope

This security review covers:

- React frontend
- Django REST API
- PostgreSQL database
- Amazon EC2 deployment
- Amazon RDS
- Amazon Bedrock integration
- IAM permissions
- Secrets and environment variables
- Nginx and Gunicorn
- Application logs and student-data privacy

## 2. Sensitive Data Inventory

The application may process:

- Student names
- Academic programmes
- Year of study
- Technical and professional skills
- Career interests
- Internship goals
- Resume or career-related text
- AI-generated recommendations

## 3. Main Assets

- Student records
- PostgreSQL database
- Django API
- Amazon Bedrock access
- AWS account resources
- Application source code
- Environment variables and credentials

## 4. Initial Threats

- Unauthorized access to student profiles
- Excessive requests to the AI endpoint
- Malicious or oversized user input
- Exposure of database credentials
- Detailed production error messages
- Sensitive information appearing in logs
- Over-permissive IAM permissions
- Public network ports that are not required
- Interception of information over plain HTTP
- Vulnerable third-party dependencies

## 5. Baseline Findings
### Django Deployment Check

The initial Django production deployment check reported six warnings:

1. DEBUG was enabled.
2. The Django secret key was weak or development-oriented.
3. HTTPS redirection was not enabled.
4. HSTS was not configured.
5. Session cookies were not restricted to HTTPS.
6. CSRF cookies were not restricted to HTTPS.

The DEBUG and secret-key findings were marked for immediate correction.
The HTTPS-dependent controls were deferred until TLS/HTTPS is implemented.

### Frontend Dependency Audit

The production frontend dependency audit reported zero known
vulnerabilities at the time of testing.

### Repository Secret Review

Only environment-variable example files were tracked. A further review
was scheduled to confirm that they contain placeholders rather than
real credentials.

## 6. Security Improvements Implemented

To be completed during Week 5.

## 7. Security Testing Evidence

To be completed during Week 5.

## 8. Remaining Risks

To be completed after implementation.

### Security Improvement 4: Privacy-Safe Logging and Response Hardening

The application logging configuration was hardened to prevent verbose
production logs and reduce the possibility of sensitive student or AWS
information being exposed. Application logs record operational events such as
provider failures and profile identifiers, but do not record names, resume
content, career-input content, database passwords, AWS credentials, or complete
AI responses.

The following response-security controls were explicitly enabled:

- MIME-type sniffing protection
- Clickjacking protection
- Same-origin referrer policy
- Same-origin cross-origin opener policy
- Hidden Nginx version information
- A 128 KiB request-body limit at both Nginx and Django layers

Remaining limitation: the current demonstration deployment uses HTTP. Transport
encryption, secure cookies, HTTPS redirection, and HSTS require a domain and
working TLS certificate before being enabled.
