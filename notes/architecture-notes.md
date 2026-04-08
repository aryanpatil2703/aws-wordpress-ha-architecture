# Architecture Notes — Highly Available WordPress on AWS

## Overview

This project deploys a WordPress web application on AWS using a **multi-tier, multi-AZ architecture** built on the LAMP stack (Linux, Apache, MySQL, PHP). The infrastructure is designed to eliminate single points of failure, scale horizontally under load, and isolate sensitive resources from direct internet exposure.

The architecture is organized into four logical layers:

1. **Public Layer** — Internet Gateway, Application Load Balancer, NAT Gateways
2. **Application Layer** — EC2 instances running WordPress inside an Auto Scaling Group
3. **Database Layer** — Amazon RDS (Aurora MySQL) in private subnets
4. **Shared Storage Layer** — Amazon EFS for persistent WordPress content

All resources live inside a custom **Amazon VPC** spanning two Availability Zones in the `ap-south-1` (Mumbai) region.

---

## Why Multi-Tier Architecture?

A multi-tier architecture separates concerns into distinct layers. Each layer has a specific responsibility and its own security boundary. This approach provides:

- **Security isolation** — the database and application servers are not directly reachable from the internet.
- **Independent scaling** — the web tier can scale without affecting the database tier.
- **Fault containment** — a failure in one layer does not cascade to others.
- **Operational clarity** — each layer can be managed, monitored, and debugged independently.

In a single-server setup, everything (web server, database, file storage) runs on one machine. If that machine fails, the entire application goes down. The multi-tier approach eliminates this risk.

---

## Layer-by-Layer Explanation

### 1. Public Layer

The public layer contains resources that must be accessible from the internet:

- **Internet Gateway (IGW):** Attached to the VPC, it enables communication between the VPC and the public internet. Without it, nothing inside the VPC can reach or be reached from the outside.

- **Application Load Balancer (ALB):** The ALB sits in the public subnets and is the **only** resource directly exposed to the internet. It listens on HTTP (port 80) and distributes incoming requests across healthy EC2 instances in the private application subnets. The ALB performs health checks to ensure it only routes traffic to functional instances.

- **NAT Gateways:** One NAT Gateway is placed in each public subnet (one per AZ). They allow EC2 instances in private subnets to make outbound internet requests (e.g., `dnf update`, downloading WordPress) without being directly reachable from the internet. This is a one-way door: outbound traffic is allowed, inbound initiation is blocked.

**Public Subnets** have a route table entry pointing `0.0.0.0/0` to the Internet Gateway.

### 2. Application Layer

The application layer runs the actual WordPress workload:

- **EC2 Instances:** Each instance runs Amazon Linux 2023 with Apache (HTTPD), PHP 8.5, and the WordPress application. These instances are launched in **private application subnets** — they have no public IP addresses and cannot be reached directly from the internet.

- **Auto Scaling Group (ASG):** The ASG manages the lifecycle of EC2 instances. It maintains a minimum of 2 instances (one per AZ), scales up to 4 under load, and automatically replaces any instance that fails health checks. The ASG uses a **Launch Template** that embeds a user-data bootstrap script to configure each instance on first boot.

- **Launch Template:** Defines the AMI, instance type (t3.micro), security groups, and the user-data script. The script installs Apache, PHP, mounts the EFS volume, downloads WordPress if not already present, and starts the web server.

### 3. Database Layer

The database layer stores all WordPress application data:

- **Amazon RDS (Aurora MySQL):** The database runs in **private database subnets** with no public accessibility. It is configured with a Writer instance and a Reader instance across AZs for high availability. If the primary writer fails, Aurora automatically promotes the reader — this happens without application changes.

- **RDS Subnet Group:** A subnet group that includes both private database subnets, ensuring RDS can place instances in either AZ.

- **Security:** The RDS security group only allows inbound MySQL traffic (port 3306) from the EC2 web server security group. No other source can connect.

### 4. Shared Storage Layer

The shared storage layer ensures file consistency across all EC2 instances:

- **Amazon EFS:** A network file system mounted at `/var/www/html` on every EC2 instance. This means all instances read and write to the same file system. When a user uploads an image through WordPress, it is stored on EFS and immediately available to every other instance.

- Without EFS, each EC2 instance would have its own local copy of WordPress files. Uploads on one instance would not appear on another. EFS solves this by providing a single, shared, persistent file system.

- The EFS security group allows NFS traffic (port 2049) only from the EC2 security group.

---

## How Users Access the Application

The traffic flow is straightforward:

```
User (Browser)
    ↓
Internet Gateway
    ↓
Application Load Balancer (Public Subnet)
    ↓
EC2 Instance (Private App Subnet) — runs Apache + PHP + WordPress
    ↓                    ↓
Amazon RDS           Amazon EFS
(Database queries)   (File reads/writes)
```

1. A user opens the ALB DNS name in their browser.
2. The request hits the Internet Gateway and reaches the ALB.
3. The ALB selects a healthy EC2 instance from its target group and forwards the HTTP request.
4. The EC2 instance processes the request through Apache → PHP → WordPress.
5. WordPress queries the RDS database for post content, user data, and settings.
6. WordPress reads/writes files (themes, plugins, uploads) from/to the EFS mount.
7. The response travels back through the ALB to the user.

---

## Why Auto Scaling?

Auto Scaling serves two purposes:

1. **Availability:** If an EC2 instance fails (crash, health check failure, AZ outage), the ASG automatically terminates it and launches a replacement. The new instance runs the user-data script, mounts EFS, connects to RDS, and joins the target group — all without manual intervention.

2. **Elasticity:** Under high traffic, the ASG can launch additional instances (up to the configured maximum) to handle the load. When traffic subsides, it scales back down. This prevents over-provisioning during quiet periods and under-provisioning during spikes.

---

## Why Multiple Availability Zones?

Each Availability Zone is a physically separate data center (or group of data centers) within a region. Deploying across two AZs means:

- If one AZ experiences a hardware failure, power outage, or network issue, the application continues running in the other AZ.
- The ALB routes traffic only to healthy instances, so users experience no downtime during an AZ failure.
- RDS Aurora replicates data across AZs, so database availability is maintained even if one AZ goes down.

This is the foundation of **high availability** on AWS.

---

## Why Public and Private Subnets?

- **Public subnets** are for resources that need direct internet access (ALB, NAT Gateways). They have a route to the Internet Gateway.
- **Private subnets** are for resources that should not be directly reachable from the internet (EC2, RDS, EFS). They route outbound traffic through NAT Gateways.

This separation is a fundamental security practice. It reduces the attack surface by ensuring that only the ALB is exposed, while the actual compute and data layers remain hidden.

---

## Why EC2 and RDS Are Not Internet-Facing

- **EC2 instances** do not need public IPs because all user traffic arrives through the ALB. Direct access to EC2 would bypass the load balancer, break session consistency, and expose the server to attacks.
- **RDS** should never be publicly accessible. Exposing a database to the internet is one of the most common and dangerous security mistakes. By placing RDS in a private subnet with restricted security group rules, only the application servers can connect.

---

## Why NAT Gateway?

EC2 instances in private subnets cannot reach the internet directly (no route to the IGW). However, they need outbound internet access for:

- Downloading OS updates (`dnf update`)
- Installing packages (Apache, PHP, MySQL client)
- Downloading WordPress
- Reaching AWS service endpoints

The NAT Gateway provides this outbound-only connectivity. It translates private IP addresses to a public Elastic IP for outbound traffic, but does not allow inbound connections initiated from the internet.

One NAT Gateway is deployed per AZ for redundancy — if one fails, instances in the other AZ still have outbound access.

---

## Why This Architecture Is Important

This architecture mirrors real-world production deployments. Companies running WordPress at scale (media sites, e-commerce platforms, content portals) use exactly this pattern:

- Load balancing for traffic distribution
- Auto Scaling for resilience and cost efficiency
- Managed databases for reliability
- Shared file systems for consistency
- Network isolation for security

Understanding this architecture demonstrates competence in cloud infrastructure design, which is directly applicable to roles in DevOps, Cloud Engineering, and Solutions Architecture.

---

## Key Takeaways

- **Multi-tier design** separates concerns and improves security.
- **Multi-AZ deployment** eliminates single points of failure.
- **ALB + ASG** provides automatic traffic distribution and self-healing.
- **RDS** offloads database management to a managed service with built-in HA.
- **EFS** ensures file consistency across multiple compute instances.
- **NAT Gateway** enables private instances to access the internet safely.
- **Security Groups** act as virtual firewalls controlling traffic between layers.
- The architecture is **horizontally scalable** — adding capacity means adding instances, not upgrading hardware.
