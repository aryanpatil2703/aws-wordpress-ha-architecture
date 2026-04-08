
## Highly Available Web Application Deployment on AWS using LAMP Architecture

*A robust, fault-tolerant, and scalable cloud infrastructure project deploying WordPress on AWS.*

This project demonstrates the deployment of a highly available web application (WordPress) on Amazon Web Services (AWS) using the standard LAMP (Linux, Apache, MySQL, PHP) stack. The infrastructure spans multiple Availability Zones to ensure redundancy, uses an Application Load Balancer to distribute traffic, Auto Scaling to adapt to demand, and Amazon RDS and EFS to provide managed, highly accessible data tiers. 

---

## 📌 Problem Statement
Single-server web deployments are prone to single points of failure, downtime during traffic spikes, and data loss. For businesses to remain competitive, they require a resilient architecture that scales automatically and self-heals during instance failures, minimizing service disruption.

---

## 🎯 Objective
To architect and provision a scalable, fault-tolerant, and dynamic AWS environment that hosts a LAMP-based application (WordPress). The project prioritizes high availability, security through network isolation (VPC, Subnets), and centralized file/data storage.

---

## ⚙️ Tech Stack
- **OS Linux:** Amazon Linux 2023 / Ubuntu
- **Web Server:** Apache (HTTPD)
- **Database:** MySQL (Amazon RDS engine)
- **Programming Language:** PHP 8+
- **Application:** WordPress

---

## ☁️ AWS Services Used
- **Compute:** Amazon EC2, Auto Scaling Groups (ASG)
- **Networking:** Amazon VPC, Public & Private Subnets, Internet Gateway (IGW), NAT Gateway, Route Tables
- **Load Balancing:** Application Load Balancer (ALB)
- **Storage:** Amazon EFS (Elastic File System), Amazon EBS (Elastic Block Store)
- **Database:** Amazon RDS (Relational Database Service - Multi-AZ)
- **Security:** Security Groups, IAM Roles

---

## 🏗️ Architecture Explanation
The infrastructure is built inside a custom **Virtual Private Cloud (VPC)**. The VPC is divided into **Public Subnets** (for the Application Load Balancer, NAT Gateways, and Bastion Hosts) and **Private Subnets** (where the actual EC2 Web Servers, RDS Database, and EFS reside). 
- Incoming HTTP/HTTPS traffic hits the **Application Load Balancer**, which distributes it across EC2 instances in multiple Availability Zones.
- The web servers (EC2) are managed by an **Auto Scaling Group**, scaling out during high traffic and scaling in during idle times.
- These servers mount a shared **Amazon EFS** directory containing the WordPress core files, ensuring that no matter which EC2 instance serves the user, the website content is exactly the same.
- The state and database queries are offloaded to a fully managed **Amazon RDS** database instance operating in a private subnet.

### 🗺️ Architecture Diagram
*(Insert Architecture Diagram via the `architecture-diagram` folder here)*
![Architecture Diagram](architecture-diagram/aws-lamp-architecture.png)

---

## 🚀 Step-by-Step Build Summary
1. **Networking Setup:** Created a VPC, 2 Public Subnets, 4 Private Subnets (2 for App, 2 for DB), configured Route Tables with IGW and NAT Gateway.
2. **Security Groups:** Configured SGs for ALB (HTTP/HTTPS in), Web Servers (HTTP from ALB), EFS (NFS from Web Servers), and RDS (MySQL from Web Servers).
3. **Storage & DB Layer:** Provisioned an Amazon EFS file system and an RDS MySQL Multi-AZ database.
4. **Compute & Load Balancing:** Created an Application Load Balancer in public subnets.
5. **Launch Template:** Created a Launch Template embedding a user-data script to boot instances, mount EFS, connect to RDS, and start Apache/PHP.
6. **Auto Scaling:** Deployed an Auto Scaling Group utilizing the Launch Template, attached to the ALB target group.

---

## 🔄 Deployment Flow
1. Developer pushes code/assets or Administrator modifies WordPress via Admin Dashboard.
2. Changes in WordPress media/plugins are saved to the persistent shared Amazon EFS.
3. Database changes are securely committed to the private Amazon RDS instance.
4. If an EC2 instance crashes, the ALB stops routing traffic to it; the ASG terminates the failed instance and provisions a new one automatically.
5. The new instance runs the bootstrap user-data script, mounts the EFS, connects to the RDS, and joins the Load Balancer target group seamlessly.

---

## ✨ Key Features
- **High Availability:** Resources deployed across two Availability Zones (Multi-AZ).
- **Auto Scaling:** Adjusts number of web servers dynamically based on CPU utilization.
- **Shared State:** EFS ensures a centralized, sync-free file system for all instances.
- **Managed Database:** Automated backups and patching via Amazon RDS.
- **Decoupled Architecture:** Layered network (App layer vs Data layer).

---

## 📸 Screenshots

### 🌐 VPC Resource Map
The VPC resource map shows the complete network layout: **6 subnets** (2 Public, 2 Application, 2 Data) across **2 Availability Zones** (ap-south-1a and ap-south-1b), **4 Route Tables** (including dedicated NAT routes), and **3 Network Connections** (Internet Gateway + 2 NAT Gateways).

![VPC Resource Map](screenshots/VPC_Resource_Map.png)

---

### ⚖️ Application Load Balancer (ALB)
The **Wordpress-ALB** is an internet-facing Application Load Balancer deployed across two Availability Zones (ap-south-1a and ap-south-1b). It is in **Active** status, distributing incoming HTTP traffic to healthy EC2 instances in the private application subnets.

![Application Load Balancer](screenshots/Load_balancer.png)

---

### 🗺️ ALB Resource Map — Target Health
The ALB resource map confirms end-to-end traffic flow: the HTTP:80 listener forwards traffic via the **Wordpress-TargetGroup** to **2 registered EC2 targets**, both reporting **Healthy** status on Port 80. This validates that the Load Balancer is correctly routing requests to the WordPress web servers.

![ALB Resource Map](screenshots/Load_Balancer_Resource_Map.png)

---

### 📈 Auto Scaling Group (ASG)
The **Wordpress-ASG** manages EC2 instance lifecycle with a desired capacity of **2**, scaling limits of **2–4 instances**. Under the Instance Management tab, both EC2 instances (t3.micro) are shown as **InService** and **Healthy** across separate Availability Zones (aps1-az3 and aps1-az1), ensuring Multi-AZ resilience.

![Auto Scaling Group](screenshots/Auto_Scaling_Group.png)

---

### 📋 Launch Template
The **WP-WebServers-LT** launch template defines the blueprint for every EC2 instance the ASG provisions. It specifies the AMI, instance type (t3.micro), Security Group assignments, and embeds the user-data bootstrap script that automatically installs Apache, PHP, mounts EFS, and deploys WordPress on first boot.

![Launch Template](screenshots/WP_Webservers_Launch_Template.png)

---

### 🗄️ Amazon RDS — Database
The **wordpress-db** Aurora MySQL cluster is in **Available** state in ap-south-1, running with a **Writer instance** and a **Reader instance** (both db.t3.small). This Multi-AZ configuration ensures database-level high availability — if the primary writer fails, the reader is automatically promoted.

![RDS Database](screenshots/RDS_Database.png)

---

### 📂 Amazon EFS — Shared File System
The **Wordpress-EFS** elastic file system is in **Available** state with automatic backups enabled and encryption at rest. It uses **General Purpose** performance mode with **Elastic** throughput. All EC2 instances mount this shared volume at `/var/www/html`, ensuring WordPress media uploads, plugins, and themes remain synchronized across every instance.

![EFS File System](screenshots/EFS_File_System.png)

---

### 🖥️ Live WordPress Admin Dashboard
WordPress is fully operational and accessible via the ALB DNS name. The admin dashboard shows published posts, confirming that the application layer (Apache + PHP + WordPress) is working correctly and connected to the RDS database backend.

![WordPress Admin Dashboard](screenshots/Live_WP_Frontend.png)

---

### 🐘 PHP Info Page — Server Verification
The `phpinfo.php` page accessed through the ALB confirms that **PHP 8.5.3** is running on **Amazon Linux 2023** with the **FPM/FastCGI** server API. Key extensions like `mysqli`, `pdo_mysql`, and `opcache` are loaded, validating the complete LAMP stack configuration on the EC2 instances.

![PHP Info Page](screenshots/Live_PHPInfo_Page.png)

---

## 📜 User Data / Bootstrap Script
The script used for provisioning EC2 instances can be found in `user-data/bootstrap.sh`. It automatically handles:
- Updating system packages
- Installing Apache, PHP, and MySQL CLI
- Mounting the EFS volume to `/var/www/html`
- Downloading and unzipping WordPress (if not already present)
- Setting up appropriate permissions

---

## 🎓 What I Learned
- Structuring VPC components efficiently (Public vs. Private tiering).
- Using NAT Gateways for private instances to fetch internet updates securely.
- Mounting an EFS volume dynamically upon instance boot using user-data.
- Understanding how Application Load Balancers verify instance health before routing traffic.

---

## 🚧 Challenges Faced
- **EFS File Permissions:** Dealing with Linux owner/group permissions on a network-mounted drive for Apache to write perfectly. 
- **Database Connectivity:** Ensuring the EC2 security group rules precisely mapped to the RDS and EFS security groups.

---

## 🔮 Future Improvements
- **CDN Integration:** Putting Amazon CloudFront over the ALB for Edge caching and lower latency.
- **HTTPS/SSL Security:** Issuing an SSL certificate via AWS Certificate Manager (ACM) to encrypt transit data.
- **Infrastructure as Code (IaC):** Rewriting the complete setup using AWS CloudFormation or Terraform instead of manual console clicks.

---

## 🎮 Demo Instructions
1. Navigate to the ALB DNS Name: `http://YOUR-ALB-DNS-NAME.REGION.elb.amazonaws.com`
2. You should see the WordPress installation/home screen.
3. Simulate failure by manually terminating one of the EC2 instances in the AWS Console. 
4. Watch the ASG spin up a replacement, and the site remains online throughout.

---

## 💰 Cost Awareness & Cleanup
⚠️ **Important Notice:** The resources in this architecture (NAT Gateway, ALB, RDS, multiple EC2s) can incur significant AWS costs if left running. 

**Cleanup Steps:**
1. Delete the Auto Scaling Group (this terminates the EC2 instances).
2. Delete the Application Load Balancer and Target Groups.
3. Delete the NAT Gateway and release the Elastic IP.
4. Delete the RDS database instance.
5. Delete the EFS file system and mount targets.
6. Finally, delete the VPC.

---

## 🏁 Conclusion
This project proves the capability to shift an application from a traditional single-node setup to a modern, cloud-native paradigm. It successfully handles node loss gracefully, scales transparently, and adheres to AWS Best Practices for Reliability and Security.
