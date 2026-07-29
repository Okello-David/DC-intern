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
### Security Improvement 5: AWS Infrastructure Hardening

A read-only AWS security review was performed covering:

- EC2 instance metadata configuration
- EBS volume encryption
- EC2 and RDS security-group rules
- RDS public accessibility and storage encryption
- EC2 IAM-role permissions
- Systems Manager Parameter Store parameter types

The review followed the principles of private database access, encrypted
storage, workload IAM roles, temporary credentials, least privilege and
encrypted secret storage.

Detailed findings and remediation evidence were recorded without including
AWS account numbers, credentials, database endpoints or parameter values.

## Security Improvements Completed

1. Production-safe Django configuration
   - DEBUG defaults to False.
   - SECRET_KEY is required from the environment.
   - HTTPS controls are environment-driven.

2. AI endpoint abuse protection
   - Burst and daily throttling were applied.
   - Repeated requests return HTTP 429.
   - Throttling reduces accidental or malicious Bedrock costs.

3. Input validation and data-integrity protection
   - User text is trimmed and validated server-side.
   - Empty, oversized and unsafe input is rejected.
   - Duplicate skills are prevented.
   - Generated recommendations are read-only to clients.
   - Request bodies are limited to 128 KiB.

4. Privacy-safe logging and response hardening
   - Debug-level production logging is disabled.
   - Student content and credentials are excluded from logs.
   - MIME sniffing, clickjacking and referrer protections are enabled.
   - Nginx version information is hidden.

5. AWS infrastructure hardening
   - RDS is private and encrypted.
   - PostgreSQL is accessible only from the EC2 security group.
   - EC2 uses an IAM role instead of static AWS access keys.
   - Sensitive Parameter Store values use SecureString.
   - EBS encryption and instance metadata controls were reviewed.
   - No unnecessary public database, SSH or application ports are open.

## Security Testing Performed

- Django system checks
- Django deployment checks
- Full automated backend test suite
- Serializer validation tests
- AI throttle tests
- Security response-header tests
- Frontend dependency audit
- Repository credential-pattern scan
- AWS IAM and network configuration review
- RDS privacy and encryption review

## Remaining Risks

The current MVP still has the following limitations:

- The public demonstration address uses HTTP rather than HTTPS.
- Authentication and per-user record ownership are not yet implemented.
- Anyone who knows the public address may access the public CRUD endpoints.
- DRF throttling uses the application cache and is not full DDoS protection.
- The application runs on one EC2 instance and has no high availability.
- The public IP may change when EC2 is stopped and restarted.
- Automated database restore testing has not yet been completed.
- Real personal, confidential or resume data must not be used until HTTPS,
  authentication and privacy controls are completed.

## Week 5 Conclusion

The cybersecurity review identified risks across the application, deployment,
AI integration and AWS infrastructure. Five major groups of improvements were
implemented and tested. The system is safer for controlled MVP demonstration,
but it is not yet suitable for processing sensitive production student data.
