# Deployment Notes — Highly Available WordPress on AWS

> A step-by-step guide to recreating this project from scratch. Each step includes what was done, why it was done, what to verify, and common mistakes to avoid.

---

## Step 1: Create the VPC

**What:** Created a custom VPC with CIDR block `10.0.0.0/16`.

**Why:** A VPC is the foundational networking container. All AWS resources (subnets, EC2, RDS, etc.) live inside it. Using a custom VPC gives full control over IP addressing, routing, and security — unlike the default VPC that comes pre-configured.

**Verify:**
- VPC appears in the VPC Dashboard with state "Available"
- CIDR block is correct

**Common mistakes:**
- Using a CIDR range that is too small (e.g., `/24`) — this limits the number of subnets and IPs available.
- Forgetting to enable DNS resolution and DNS hostnames (covered in Step 3).

---

## Step 2: Create Subnets

**What:** Created 6 subnets across 2 Availability Zones:

| Subnet Name | Type | AZ | CIDR |
|---|---|---|---|
| Public Subnet A | Public | ap-south-1a | 10.0.1.0/24 |
| Public Subnet B | Public | ap-south-1b | 10.0.2.0/24 |
| Application Subnet A | Private | ap-south-1a | 10.0.3.0/24 |
| Application Subnet B | Private | ap-south-1b | 10.0.4.0/24 |
| Data Subnet A | Private | ap-south-1a | 10.0.5.0/24 |
| Data Subnet B | Private | ap-south-1b | 10.0.6.0/24 |

**Why:** Separating resources into subnets provides network isolation. Public subnets host the ALB and NAT Gateways. Application subnets host EC2 instances. Data subnets host RDS. Spreading across two AZs ensures high availability.

**Verify:**
- All 6 subnets appear under the correct VPC
- Each subnet is in the intended AZ
- CIDR blocks do not overlap

**Common mistakes:**
- Placing all subnets in the same AZ — this defeats the purpose of multi-AZ design.
- Using overlapping CIDR blocks — AWS will reject this.
- Forgetting to create data subnets for the RDS subnet group.

---

## Step 3: Enable DNS Resolution and DNS Hostnames

**What:** Edited VPC settings to enable both "DNS resolution" and "DNS hostnames."

**Why:** Required for RDS endpoints to resolve properly. Without DNS hostnames, EC2 instances cannot resolve the RDS endpoint like `wordpress-db.cluster-xxxx.ap-south-1.rds.amazonaws.com`. Also required for EFS DNS-based mounting.

**Verify:**
- In VPC details, both DNS settings show "Enabled"

**Common mistakes:**
- Skipping this step and then wondering why the RDS endpoint does not resolve from EC2.

---

## Step 4: Create and Attach Internet Gateway

**What:** Created an Internet Gateway (IGW) named `wp-igw` and attached it to the VPC.

**Why:** The IGW enables communication between the VPC and the public internet. Without it, nothing in the VPC can reach or be reached from the internet — the ALB would not work, and NAT Gateways would have no upstream connectivity.

**Verify:**
- IGW shows state "Attached" to the correct VPC

**Common mistakes:**
- Creating the IGW but forgetting to attach it to the VPC.
- Creating multiple IGWs — each VPC can only have one.

---

## Step 5: Create Public Route Table

**What:** Created a route table named `wp-public-rt` with a route `0.0.0.0/0 → IGW`. Associated both public subnets with this route table.

**Why:** This route tells traffic in the public subnets that "anything destined for the internet should go through the Internet Gateway." Without this, the ALB and NAT Gateways in the public subnets would have no internet connectivity.

**Verify:**
- Route table has the `0.0.0.0/0 → igw-xxxx` route
- Both public subnets are explicitly associated with this route table

**Common mistakes:**
- Forgetting to associate the subnets — they may fall back to the main route table which does not have an IGW route.
- Adding the IGW route to private subnet route tables (this would make them public).

---

## Step 6: Create NAT Gateways

**What:** Created two NAT Gateways — one in each public subnet. Allocated an Elastic IP for each.

| NAT Gateway | Subnet | Purpose |
|---|---|---|
| WP-NATGateway-A | Public Subnet A | Outbound internet for App Subnet A |
| WP-NATGateway-B | Public Subnet B | Outbound internet for App Subnet B |

**Why:** EC2 instances in private subnets need outbound internet access (for updates, package installs, WordPress download) but should not be directly reachable from the internet. NAT Gateways provide this one-way outbound access. One per AZ ensures redundancy.

**Verify:**
- Both NAT Gateways show state "Available"
- Each has an Elastic IP assigned
- Each is in a public subnet

**Common mistakes:**
- Placing a NAT Gateway in a private subnet — it needs to be in a public subnet to reach the IGW.
- Using only one NAT Gateway — if that AZ goes down, instances in the other AZ lose outbound access.
- Forgetting to allocate an Elastic IP — NAT Gateways require one.

---

## Step 7: Create Private Route Tables

**What:** Created two route tables for the private application subnets:

| Route Table | Subnet | Default Route |
|---|---|---|
| RouteNat A | Application Subnet A | 0.0.0.0/0 → NAT Gateway A |
| RouteNat B | Application Subnet B | 0.0.0.0/0 → NAT Gateway B |

**Why:** Each private application subnet needs a route to the internet through its respective NAT Gateway. This ensures that EC2 instances can download packages and updates during bootstrap.

**Verify:**
- Each route table has the `0.0.0.0/0 → nat-xxxx` route
- Each application subnet is associated with the correct route table

**Common mistakes:**
- Pointing both subnets to the same NAT Gateway — reduces AZ redundancy.
- Forgetting to associate the subnets with the route tables.
- Adding an IGW route to private route tables — this would make the subnet public.

---

## Step 8: Create Security Groups for RDS

**What:** Created a security group for the RDS database:

| Rule | Type | Port | Source |
|---|---|---|---|
| Inbound | MySQL/Aurora | 3306 | EC2 Web Server Security Group |

**Why:** The database should only accept connections from the WordPress web servers. By referencing the EC2 security group as the source, we ensure that only instances belonging to that group can connect — regardless of their specific IP addresses.

**Verify:**
- Security group exists with the correct inbound rule
- The source is the EC2 security group (not `0.0.0.0/0`)

**Common mistakes:**
- Allowing `0.0.0.0/0` on port 3306 — this exposes the database to the entire internet.
- Using IP addresses instead of security group references — IPs change when instances are replaced.

---

## Step 9: Create RDS Subnet Group

**What:** Created a DB subnet group containing both Data Subnet A and Data Subnet B.

**Why:** RDS requires a subnet group to know which subnets it can place database instances in. The group must span at least two AZs for Multi-AZ deployments.

**Verify:**
- Subnet group shows both data subnets
- Status is "Complete"

**Common mistakes:**
- Including public subnets in the DB subnet group — the database would be placed in a public subnet.
- Using subnets from only one AZ — RDS requires at least two AZs.

---

## Step 10: Create RDS Database

**What:** Created an Aurora MySQL cluster named `wordpress-db` with:
- Engine: Aurora MySQL
- Instance class: db.t3.small
- Multi-AZ: Yes (Writer + Reader)
- Public accessibility: No
- VPC: Custom VPC
- Subnet group: The DB subnet group from Step 9
- Security group: The RDS security group from Step 8

**Why:** RDS provides a fully managed MySQL-compatible database. Aurora's Multi-AZ configuration means automatic failover — if the writer fails, the reader is promoted. This eliminates the need to manage database replication manually.

**Verify:**
- Cluster status is "Available"
- Both writer and reader instances are "Available"
- The **Writer endpoint** is noted (this is what WordPress connects to)
- Public accessibility is "No"

**Common mistakes:**
- Enabling public accessibility — this is a critical security error.
- Using the Reader endpoint in `wp-config.php` — WordPress needs the Writer endpoint for both reads and writes.
- Forgetting the database name, username, or password — these are needed for the user-data script.

---

## Step 11: Create Security Groups for EFS

**What:** Created a security group for EFS:

| Rule | Type | Port | Source |
|---|---|---|---|
| Inbound | NFS | 2049 | EC2 Web Server Security Group |

**Why:** EFS mount targets need to accept NFS connections from the EC2 instances. Restricting the source to the EC2 security group ensures only web servers can mount the file system.

**Verify:**
- Security group has inbound rule for NFS (2049) from the EC2 SG

---

## Step 12: Create EFS File System and Mount Targets

**What:** Created an EFS file system named `Wordpress-EFS` with:
- Performance mode: General Purpose
- Throughput mode: Elastic
- Encryption: Enabled
- Automatic backups: Enabled

Created mount targets in both application subnets using the EFS security group.

**Why:** EFS provides a shared file system that all EC2 instances mount at `/var/www/html`. This ensures WordPress files (themes, plugins, media uploads) are consistent across all instances. Without EFS, each instance would have its own local copy, and uploads on one instance would not appear on another.

**Verify:**
- EFS shows "Available"
- Mount targets exist in both application subnets
- Note the **EFS File System ID** (e.g., `fs-06f3ea2e4e28e2318`) — needed for the user-data script

**Common mistakes:**
- Creating mount targets in the wrong subnets (e.g., public subnets instead of application subnets).
- Using the wrong security group on mount targets.
- Forgetting to note the file system ID for the bootstrap script.

---

## Step 13: Create Security Groups for ALB and Web Servers

**What:** Created two security groups:

**ALB Security Group:**

| Rule | Type | Port | Source |
|---|---|---|---|
| Inbound | HTTP | 80 | 0.0.0.0/0 |
| Inbound | HTTPS | 443 | 0.0.0.0/0 |

**EC2 Web Server Security Group:**

| Rule | Type | Port | Source |
|---|---|---|---|
| Inbound | HTTP | 80 | ALB Security Group |

**Why:** The ALB must accept traffic from the internet. The EC2 instances should only accept traffic from the ALB — not directly from the internet. This layered security ensures all traffic passes through the load balancer.

**Verify:**
- ALB SG allows HTTP/HTTPS from `0.0.0.0/0`
- EC2 SG allows HTTP from the ALB SG only
- No direct internet access to EC2

**Common mistakes:**
- Allowing `0.0.0.0/0` on the EC2 security group — this bypasses the ALB.
- Forgetting to allow the ALB SG as the source for EC2 — health checks will fail.

---

## Step 14: Create Application Load Balancer

**What:** Created an internet-facing ALB named `Wordpress-ALB` in both public subnets with the ALB security group.

**Why:** The ALB is the single entry point for user traffic. It distributes requests across EC2 instances and performs health checks to route traffic only to healthy instances.

**Verify:**
- ALB shows state "Active"
- Deployed in both public subnets
- DNS name is generated (this is the URL users will access)

**Common mistakes:**
- Placing the ALB in private subnets — it cannot receive internet traffic there.
- Using the wrong security group.

---

## Step 15: Create Target Group and Health Check

**What:** Created a target group named `Wordpress-TargetGroup` with:
- Target type: Instance
- Protocol: HTTP
- Port: 80
- Health check path: `/` or `/phpinfo.php`

Attached it to the ALB's HTTP:80 listener.

**Why:** The target group defines which instances receive traffic and how the ALB checks their health. If an instance fails the health check (e.g., Apache is down), the ALB stops sending traffic to it.

**Verify:**
- Target group is associated with the ALB
- Health check path returns HTTP 200

**Common mistakes:**
- Setting the health check to a path that does not exist — all instances will show "unhealthy."
- Forgetting to attach the target group to the ALB listener.

---

## Step 16: Create Launch Template with User Data

**What:** Created a launch template named `WP-WebServers-LT` with:
- AMI: Amazon Linux 2023
- Instance type: t3.micro
- Security groups: EC2 Web Server SG, EFS SG
- User data: Bootstrap script (see below)

**Why:** The launch template is the blueprint for every EC2 instance the ASG creates. The user-data script runs on first boot and automates the entire setup — no manual SSH configuration needed.

**Verify:**
- Launch template details show the correct AMI, instance type, and security groups
- User data section contains the bootstrap script

---

## Step 17: Create Auto Scaling Group

**What:** Created an ASG named `Wordpress-ASG` with:
- Launch template: WP-WebServers-LT
- Subnets: Application Subnet A, Application Subnet B
- Desired capacity: 2
- Minimum: 2
- Maximum: 4
- Target group: Wordpress-TargetGroup

**Why:** The ASG manages instance lifecycle. It launches 2 instances (one per AZ), monitors their health, and replaces failures automatically. Combined with the ALB, this provides self-healing capability.

**Verify:**
- ASG shows 2 instances "InService"
- Both instances are "Healthy" in the target group
- Instances are spread across both AZs

**Common mistakes:**
- Selecting the wrong subnets (e.g., public instead of private application subnets).
- Not attaching the target group — instances will launch but will not receive ALB traffic.
- Setting desired capacity to 0 accidentally.

---

## Step 18: Verify the WordPress Site

**What:** Opened the ALB DNS name in a browser.

**Why:** This confirms end-to-end connectivity: DNS → IGW → ALB → EC2 → RDS + EFS → WordPress response.

**Verify:**
- WordPress installation page or home page loads
- `/phpinfo.php` shows PHP version and configuration
- `/wp-admin` dashboard is accessible after login

---

## User-Data Script Explained

The bootstrap script runs automatically when each EC2 instance first boots. It performs the following:

1. **System update:** `dnf update -y` — ensures all packages are current.
2. **Package install:** Installs Apache (httpd), PHP 8+, PHP MySQL extensions, MariaDB client, and EFS utilities.
3. **Enable Apache:** Starts and enables the `httpd` service to run on boot.
4. **Mount EFS:** Adds the EFS filesystem to `/etc/fstab` and mounts it at `/var/www/html`.
5. **Download WordPress:** If WordPress is not already on the EFS, downloads and extracts it.
6. **Set permissions:** Sets `apache:apache` ownership and `755` permissions on the web root.
7. **Restart Apache:** Ensures Apache picks up all changes.

---

## Values That Must Be Replaced in the Script

Before using the bootstrap script, replace these placeholders:

| Placeholder | What to use | Where to find it |
|---|---|---|
| `EFS_ID` | Your EFS File System ID | EFS Console → File Systems |
| `REGION` | Your AWS region | e.g., `ap-south-1` |
| DB Name | The database name you created in RDS | RDS Console → Configuration |
| DB Username | The master username for RDS | Set during RDS creation |
| DB Password | The master password for RDS | Set during RDS creation |
| DB Host | The RDS Writer Endpoint | RDS Console → Connectivity → Writer Endpoint |

> **Important:** Never hardcode credentials in a public repository. Use environment variables, AWS Secrets Manager, or parameter store in production.

---

## Post-Deployment Verification

After the site loads through the ALB DNS:

1. **Complete WordPress setup:** Choose language, set site title, create admin user.
2. **Create a test post:** Write and publish a blog post to confirm RDS connectivity.
3. **Upload media:** Upload an image to confirm EFS write access.
4. **Test failover:** Terminate one EC2 instance from the console. Watch the ASG replace it. Verify the site remains accessible through the ALB.
5. **Verify persistence:** After the new instance boots, check that your test post and uploaded image are still present — confirming RDS and EFS persistence.
