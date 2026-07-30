# Final Project Summary

## Project Title

AI-Powered Student Career and Internship Assistant

## Problem Addressed

Many university students have academic knowledge but struggle to identify
suitable career paths, understand their missing skills, choose useful portfolio
projects and prepare effectively for internships.

The application helps students organise their academic and career information
and receive a structured Skill Gap Analysis based on their profile, current
skills, career interests and internship goals.

## Target Users

The main users are university students studying:

- Software Engineering
- Computer Science
- Information Technology
- Information Systems
- Cybersecurity
- Data Science
- Computer Engineering
- Other related computing programmes

## Main Features

- Student profile creation
- Skill recording and confidence assessment
- Career and internship goal submission
- Resume or career-input submission
- AI-assisted Skill Gap Analysis
- Structured recommendations and learning plans
- Persistent recommendation storage
- Server-side validation and abuse protection
- Cloud deployment

## Technology Stack

### Frontend

- React
- Vite
- JavaScript
- HTML and CSS

### Backend

- Python
- Django
- Django REST Framework
- Gunicorn

### Data Storage

- SQLite for local development
- PostgreSQL on Amazon RDS for cloud deployment

### Cloud and Infrastructure

- Amazon EC2
- Amazon RDS
- Amazon Bedrock
- Amazon VPC
- AWS IAM
- AWS Systems Manager
- AWS Systems Manager Parameter Store
- Amazon CloudWatch
- Nginx

### Development and Operations

- Git and GitHub
- Linux
- Terraform learning
- Automated backend testing
- Environment-variable configuration

## Application Architecture

A student accesses the React frontend through Nginx on Amazon EC2. Nginx serves
the frontend and forwards requests beginning with `/api` to Gunicorn. Gunicorn
runs the Django REST API.

Django validates the submitted data and stores profiles, skills, career inputs
and recommendations in PostgreSQL on private Amazon RDS subnets.

For Skill Gap Analysis, Django calls Amazon Bedrock through the EC2 IAM role.
The generated recommendation is returned to the frontend and stored in RDS.

## Security Controls

- Production DEBUG mode disabled
- Strong environment-provided Django secret key
- Private and encrypted RDS database
- Database access restricted to the EC2 security group
- EC2 IAM role instead of static AWS access keys
- Systems Manager Session Manager instead of public SSH
- SecureString storage for sensitive parameters
- Server-side input validation
- Request-body size restrictions
- Burst and daily AI endpoint throttling
- Read-only generated recommendations
- Privacy-aware logging
- Secure response headers
- Hidden Nginx version information
- Dependency and repository-secret checks

## Current Limitations

- The demonstration deployment currently uses HTTP rather than HTTPS.
- Authentication and per-user ownership are not yet implemented.
- The application runs on one EC2 instance.
- The EC2 public IP may change after stopping and starting the instance.
- DRF throttling is basic application-level protection rather than full
  distributed DDoS prevention.
- Real sensitive student or resume information should not be entered until
  HTTPS and authentication are implemented.

## Future Improvements

- Add user registration and authentication
- Enforce per-user record ownership
- Add a custom domain and HTTPS certificate
- Place the backend behind an Application Load Balancer
- Host the frontend in private S3 behind CloudFront
- Use a shared Redis cache for distributed throttling
- Add automated CI/CD
- Manage infrastructure fully using Terraform
- Add monitoring dashboards and operational alarms
- Add database backup-restore exercises
