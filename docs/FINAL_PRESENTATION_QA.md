# Final Presentation Questions and Answers

## What problem does the application solve?

It helps university students translate their academic learning into practical
career preparation by identifying strengths, missing skills, useful projects
and internship-preparation actions.

## Why did you choose Django?

Django provides structured backend development, database models, validation,
security features and strong support for REST APIs through Django REST
Framework.

## Why did you use React?

React supports reusable components and a responsive interactive interface for
profiles, skills, career inputs and recommendations.

## Why PostgreSQL instead of SQLite in production?

SQLite is suitable for local development but is file-based. PostgreSQL provides
a dedicated relational database service with better concurrency, durability
and production management.

## Why is RDS private?

The database should not accept direct internet connections. Its security group
allows PostgreSQL only from the EC2 application security group.

## How does the frontend communicate with the backend?

The frontend uses relative `/api` addresses. Nginx receives those requests and
forwards them internally to Gunicorn and Django.

## Why use Nginx?

Nginx serves the built React files, receives public HTTP traffic, forwards API
requests and applies request and response controls.

## Why use Gunicorn?

Django's development server is not intended for production. Gunicorn runs the
Django WSGI application as a managed production service.

## Is the AI response real?

The production system uses Amazon Bedrock. The application also retains a
clearly labelled local mock provider for offline development and fallback
testing.

## Where is the Bedrock API key?

There is no Bedrock API key. The EC2 IAM role supplies temporary AWS
credentials to Boto3.

## How did you protect Bedrock costs?

The AI endpoint has burst and daily throttling. Requests and generated output
are also limited.

## How are secrets protected?

Secrets are excluded from Git, stored in protected production environment
configuration and, where applicable, stored in Systems Manager Parameter Store
as SecureString values.

## What security improvements did you implement?

I disabled unsafe production defaults, strengthened secret handling, added API
throttling, added server-side validation, made recommendations read-only,
limited request sizes, hardened logging and headers, and reviewed AWS IAM,
security groups, encryption and metadata settings.

## Why is HTTPS not enabled?

The current MVP uses a changing EC2 public IP and has no permanent domain or
certificate. HTTPS controls are prepared but remain disabled until TLS is
properly configured. Only fake demonstration data is used.

## What would you improve next?

I would add authentication and per-user ownership, configure a domain and HTTPS,
host React behind CloudFront, place the backend behind a load balancer, manage
the infrastructure fully using Terraform and introduce CI/CD and monitoring.

## What was your greatest challenge?

The greatest challenge was connecting all layers—frontend, backend, private
database, AI provider, IAM, Nginx and production configuration—while keeping the
system secure and affordable.

## What did you personally contribute?

I participated in requirements analysis, development, testing, AWS
infrastructure setup, deployment, AI integration, security hardening,
troubleshooting, documentation and presentation of the completed work.
