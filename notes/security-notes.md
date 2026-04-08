# Security Notes — Highly Available WordPress on AWS

> A detailed analysis of the security controls implemented in this project and where they can be improved for production.

---

## Security Design Principles

This architecture follows the principle of **defense in depth** — multiple layers of security controls so that no single failure compromises the entire system. The key principles applied are:

1. **Least privilege** — each resource can only communicate with what it needs to.
2. **Network isolation** — sensitive resources are placed in private subnets.
3. **Single entry point** — all user traffic enters through the ALB only.
4. **No direct internet exposure** — EC2, RDS, and EFS are never publicly accessible.

---

## Why Private Subnets for EC2 and RDS

EC2 instances and the RDS database are deployed in **private subnets** — subnets that have no route to the Internet Gateway. This means:

- No public IP is assigned to these resources
- They cannot be reached directly from the internet
- An attacker scanning the internet cannot discover or connect to them
- Access is only possible through authorized internal paths (ALB → EC2, EC2 → RDS)

If EC2 instances were in public subnets with public IPs, they would be exposed to brute-force attacks, vulnerability scanners, and unauthorized access attempts. Placing them in private subnets eliminates this entire attack surface.

---

## Why Only the ALB Is Internet-Facing

The Application Load Balancer is the **only resource with a public-facing presence**. This is by design:

- The ALB acts as a **reverse proxy** — it accepts incoming HTTP requests and forwards them to EC2 instances internally.
- Users never interact directly with EC2 instances. They only see the ALB DNS name.
- The ALB can be protected with additional controls (WAF, ACLs, rate limiting) that apply to all traffic before it reaches the application.
- If an instance is compromised, the attacker is inside a private subnet with limited lateral movement options — they cannot easily pivot to the internet or other resources.

---

## Why Database Traffic Is Restricted to the Web Server Security Group

The RDS security group allows inbound MySQL/Aurora connections (port 3306) **only from the EC2 web server security group**. This means:

- Only instances that are members of the web server SG can connect to the database
- Even other resources within the same VPC cannot connect unless they belong to the correct SG
- An attacker who gains access to a non-web-server instance in the VPC still cannot reach the database
- SG-to-SG referencing is dynamic — it works regardless of IP address changes when instances are replaced

This is significantly more secure than allowing connections from a specific IP range, which can be spoofed or may become stale.

---

## Why EFS Only Allows NFS from EC2 Security Group

The same SG-to-SG restriction applies to EFS:

- The EFS security group allows NFS traffic (port 2049) only from the EC2 security group
- Only web server instances can mount the file system
- Other resources in the VPC, even in the same subnets, cannot access the shared files
- This prevents unauthorized read/write access to WordPress content, uploads, and configuration files

---

## Why Direct SSH Access Is Not Used

In a traditional setup, administrators SSH into servers using port 22 and a key pair. This approach has significant drawbacks:

- Port 22 must be opened in the security group (additional attack surface)
- SSH keys must be managed, distributed, and rotated
- A bastion host in a public subnet is needed to reach private instances (additional cost and management)
- SSH sessions are not easily logged or audited

This project uses **no SSH access at all**. Port 22 is not opened in any security group.

---

## Why Session Manager Is Safer

AWS Systems Manager Session Manager provides shell access to EC2 instances **without opening any inbound ports**:

- No port 22 needed — the EC2 security group has zero inbound rules for SSH
- No key pair management — access is controlled through IAM policies
- Session logs can be sent to CloudWatch or S3 for auditing
- Access can be restricted to specific IAM roles/users
- Sessions run through the SSM agent via outbound HTTPS (port 443), which is already allowed for NAT Gateway traffic

The SSM agent communicates outbound to AWS endpoints. No inbound connections are needed, making the instance invisible to internet scanners.

---

## Why Security Groups Are Important in Multi-Tier Setups

Security groups act as **stateful firewalls** at the resource level. In a multi-tier architecture, they enforce the boundaries between layers:

| Traffic Path | Allowed By |
|---|---|
| Internet → ALB | ALB SG: Allow HTTP/HTTPS from 0.0.0.0/0 |
| ALB → EC2 | EC2 SG: Allow HTTP from ALB SG |
| EC2 → RDS | RDS SG: Allow MySQL from EC2 SG |
| EC2 → EFS | EFS SG: Allow NFS from EC2 SG |
| EC2 → Internet (outbound) | NAT Gateway (route table) |

Each arrow is a deliberate, documented security decision. Any traffic not explicitly allowed is **denied by default** (security groups are deny-all by default for inbound traffic).

---

## Why Public Exposure of the Database Is Dangerous

Publicly accessible databases are one of the leading causes of data breaches:

- Automated bots scan for open MySQL ports (3306) across the internet 24/7
- Default credentials or weak passwords are tried within minutes of exposure
- A successful breach exposes all user data, passwords, post content, and site configuration
- WordPress stores admin credentials in the `wp_users` table — a database breach means full site takeover
- Regulatory compliance (GDPR, PCI-DSS) prohibits publicly accessible databases

By keeping RDS in a private subnet with no public endpoint, this attack vector is completely eliminated.

---

## Why Least Privilege Matters

Every IAM role, security group rule, and network configuration should grant **only the minimum permissions necessary**:

- The EC2 IAM role only has `AmazonSSMManagedInstanceCore` — enough for Session Manager, nothing more
- Security groups use SG-to-SG references instead of broad CIDR ranges
- RDS has public accessibility set to "No"
- The ALB only exposes HTTP (not arbitrary ports)

Least privilege limits the blast radius of any compromise. If an EC2 instance is somehow breached, the attacker can only reach RDS and EFS (through the SG rules that exist), not arbitrary AWS services or the internet.

---

## Security Controls Used in This Project

| Control | Implementation |
|---|---|
| Subnet isolation | EC2 and RDS in private subnets; only ALB in public subnets |
| Security groups | Layer-specific SGs with SG-to-SG references |
| Private database | RDS public accessibility: No |
| Single public entry point | ALB is the only internet-facing resource |
| No SSH access | Port 22 is not opened; Session Manager is used instead |
| IAM role for SSM | EC2 instances have a role with SSMManagedInstanceCore policy |
| No public DB endpoint | RDS endpoint resolves only within the VPC |
| EFS encryption | Encryption at rest enabled with AWS-managed key |
| RDS encryption | Storage encrypted with AWS-managed key |
| EFS access control | NFS restricted to EC2 security group only |
| No hardcoded credentials | Database credentials are not stored in public repositories |

---

## Production Security Improvements for the Future

The controls listed above are appropriate for a demo/learning project. For a production deployment, the following should be added:

### HTTPS / TLS (Transport Encryption)
- Obtain an SSL certificate from **AWS Certificate Manager (ACM)** — free for ALB use
- Configure the ALB to listen on HTTPS (port 443) and terminate TLS
- Redirect all HTTP traffic to HTTPS
- This encrypts data in transit between users and the ALB

### AWS WAF (Web Application Firewall)
- Attach a WAF to the ALB to block common web attacks
- Enable managed rule groups for WordPress-specific protections
- Block SQL injection, XSS, and known bad IPs
- Rate-limit requests to prevent DDoS and brute-force attacks on `/wp-login.php`

### Tighter IAM Policies
- Use a custom IAM policy instead of the managed `AmazonSSMManagedInstanceCore` if specific restrictions are needed
- Implement MFA for console access
- Use IAM Access Analyzer to identify overly permissive policies

### Encryption at Rest and in Transit
- Already implemented: EFS and RDS encryption at rest
- Add: Enforce SSL connections to RDS (`require_secure_transport = ON`)
- Add: HTTPS between ALB and EC2 (end-to-end encryption)

### Logging and Monitoring
- Enable **ALB access logs** to S3 for request-level visibility
- Enable **VPC Flow Logs** to capture network traffic metadata
- Enable **CloudTrail** for API-level auditing
- Set up **CloudWatch Alarms** for unusual activity (e.g., high CPU, failed health checks, unusual login patterns)
- Enable **RDS Performance Insights** and slow query logging

### Additional Hardening
- Disable WordPress XML-RPC (common attack vector)
- Use a security plugin (e.g., Wordfence) for WordPress-level protection
- Implement IP-based access restrictions for `/wp-admin`
- Use **AWS Secrets Manager** to store and rotate database credentials automatically
- Enable RDS deletion protection and backtracking (Aurora)
