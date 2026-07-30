# Final Demonstration Script

## Demonstration Objective

Show that the application supports the full student workflow from profile
creation to a stored AI-generated Skill Gap Analysis.

## Prepared Demonstration Data

Name: Demo Student

Field of Study: Software Engineering

Year of Study: Year 3

Career Interest: Cloud Engineering

Internship Goal:
Prepare for a junior cloud engineering internship involving AWS, Linux and
automation.

Skills:

1. Python — Intermediate
2. Linux — Intermediate
3. Git and GitHub — Intermediate
4. AWS — Beginner
5. Terraform — Beginner

Career Input:

I am a Software Engineering student interested in cloud engineering. I have
worked with Python, Linux, Git, AWS EC2, RDS, IAM and basic Terraform. I want to
improve my networking, automation, containers, CI/CD and monitoring skills.

## Demonstration Order

### 1. Open the application

Explain:

The React frontend is served by Nginx from an Amazon EC2 instance.

### 2. Create the student profile

Show the profile form and submit the prepared demonstration data.

Explain:

The frontend sends the request to the Django REST API through the relative
`/api` route.

### 3. Add skills

Add the prepared skills and explain the confidence levels.

### 4. Add career input

Submit the prepared career statement.

Explain:

All submitted values are validated server-side before being stored.

### 5. Generate the Skill Gap Analysis

Select Generate Skill Gap Analysis.

Explain:

Django prepares a structured prompt and calls Amazon Bedrock through the EC2
IAM role. No AWS access key is stored in the frontend or source code.

### 6. Review the recommendation

Point out the following sections:

- Career readiness summary
- Current strengths
- Missing technical skills
- Missing professional skills
- Recommended projects
- Four-week learning plan
- Internship preparation actions
- Limitations

### 7. Confirm recommendation storage

Open the recommendations API or reload the application to show that the
recommendation was stored in PostgreSQL on Amazon RDS.

### 8. Show security behaviour

Explain:

- Invalid or oversized input is rejected.
- Recommendations cannot be directly created or edited by clients.
- Excessive AI requests return HTTP 429.
- The database is private.
- AWS access uses an IAM role.
- Only HTTP port 80 is publicly open for the current MVP.

## Backup Demonstration Plan

When AWS is unavailable:

1. Show screenshots of the working live application.
2. Run the application locally using the mock AI provider.
3. Show automated tests.
4. Show the architecture diagram.
5. Explain the cloud deployment using verified AWS screenshots.
