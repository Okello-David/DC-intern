# Final Presentation Guide

## Opening Statement

Good morning. My industrial training was carried out at Definite Creations Ltd,
where I worked under the direct supervision of Mr. Daniel Lodi.

My main activities involved improving the Avotein Farms WordPress website and
developing an AI-Powered Student Career and Internship Assistant.

The second project allowed me to apply software engineering, cloud engineering,
AI integration, database management, cybersecurity, testing and technical
documentation in one practical system.

## Project Explanation

The AI-Powered Student Career and Internship Assistant helps university
students identify missing skills and prepare for internships.

A student creates a profile, records existing skills and submits a career or
internship goal. The backend sends structured student information to Amazon
Bedrock and returns a Skill Gap Analysis containing strengths, missing skills,
recommended projects, a four-week learning plan and internship-preparation
actions.

## Architecture Explanation

The browser first connects to Nginx on Amazon EC2.

Nginx serves the React frontend and forwards `/api` requests to Gunicorn.
Gunicorn runs the Django REST API.

Django stores application data in PostgreSQL on Amazon RDS. RDS is private and
accepts PostgreSQL connections only from the EC2 security group.

For AI generation, Django calls Amazon Bedrock through the EC2 IAM role.

## Major Technical Decisions

### Private RDS

The database was kept private so it could not be accessed directly from the
internet.

### Systems Manager Instead of SSH

AWS Systems Manager Session Manager was used to administer EC2 without opening
public SSH port 22 or distributing SSH private keys.

### IAM Role Instead of Static Access Keys

The EC2 instance receives temporary credentials through its IAM role. AWS keys
are not stored in the source code.

### Nginx and Gunicorn

Gunicorn runs Django as the application server. Nginx handles public HTTP
traffic, serves React files and forwards API requests.

### One Public Address for the MVP

React and Django are exposed through one Nginx address. This avoided production
localhost errors and reduced cross-origin configuration problems.

## Main Challenges

- WordPress critical error after media changes
- Python and Django version incompatibility
- Private RDS networking configuration
- Nginx and Django host configuration
- Amazon Bedrock inference-profile requirement
- Missing Python dependencies
- Production React bundle calling localhost
- DRF throttle cache affecting automated tests
- Dynamic input validation errors
- EC2 insufficient-capacity delay

## Main Lessons

Cloud deployment requires more than launching a server. It requires application
configuration, networking, IAM, secret handling, runtime compatibility,
observability, cost control, security testing and failure troubleshooting.

## Security Work

Five major security-improvement groups were completed:

1. Secure production configuration
2. AI request throttling
3. Input validation and data-integrity controls
4. Privacy-safe logging and secure response headers
5. AWS infrastructure and least-privilege review

## Honest Limitations

The current deployment is an internship MVP. It still needs HTTPS,
authentication, per-user ownership, a stable domain and stronger distributed
availability before real sensitive student data can be processed.

## Closing Statement

The industrial training strengthened my practical understanding of software
engineering and introduced me to real cloud deployment, AI integration,
cybersecurity, client communication and technical reporting.

The project also directly supports my career goal of becoming a cloud engineer.
