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

To be completed after running the security checks.

## 6. Security Improvements Implemented

To be completed during Week 5.

## 7. Security Testing Evidence

To be completed during Week 5.

## 8. Remaining Risks

To be completed after implementation.
