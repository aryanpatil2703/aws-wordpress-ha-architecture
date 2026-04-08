# Cleanup Notes — Highly Available WordPress on AWS

> A systematic guide to safely tear down all project resources without leaving billable items behind.

---

## Why Cleanup Order Matters

AWS resources have dependencies. If you try to delete a VPC while it still contains subnets, load balancers, or network interfaces, the deletion will fail. The correct approach is to delete resources from the **outermost layer inward**, starting with the resources that depend on others and finishing with the foundational networking.

**General rule:** Delete the consumer before the provider.

---

## Step-by-Step Cleanup

### Step 1: Delete the Auto Scaling Group

**What to do:** EC2 → Auto Scaling Groups → Select `Wordpress-ASG` → Delete

**Why this goes first:** The ASG continuously maintains a desired number of EC2 instances. If you delete EC2 instances directly, the ASG will immediately launch replacements. You must delete the ASG first to stop this self-healing behavior.

**What happens:** The ASG terminates all managed EC2 instances automatically during deletion.

**Set desired capacity to 0 first (optional):** This gracefully terminates instances before the ASG itself is deleted.

**Verify:** No EC2 instances with the ASG tag are running. EC2 → Instances → confirm terminated.

---

### Step 2: Delete the Application Load Balancer

**What to do:** EC2 → Load Balancers → Select `Wordpress-ALB` → Actions → Delete

**Why:** The ALB charges per hour. It also holds references to subnets and security groups that will block VPC deletion later.

**Verify:** Load Balancer no longer appears in the console.

---

### Step 3: Delete the Target Group

**What to do:** EC2 → Target Groups → Select `Wordpress-TargetGroup` → Actions → Delete

**Why:** Target groups are associated with the ALB. While they do not incur direct charges, they can create orphaned references. Clean up for hygiene.

**Verify:** Target group no longer appears in the list.

---

### Step 4: Delete the Launch Template

**What to do:** EC2 → Launch Templates → Select `WP-WebServers-LT` → Actions → Delete template

**Why:** The launch template references AMIs, security groups, and key pairs. Deleting it prevents accidental future use and cleans up the account.

**Verify:** Launch template no longer appears.

---

### Step 5: Delete the RDS Database / Cluster

**What to do:**
1. RDS → Databases → Select the Reader instance → Actions → Delete
2. Wait for the reader to be deleted
3. Select the Writer instance / Cluster → Actions → Delete
4. **Uncheck "Create final snapshot"** if you do not need it (for a demo project, you typically do not)
5. **Uncheck "Retain automated backups"**
6. Type the confirmation phrase

**Why:** RDS charges per hour. Aurora charges for both instances plus storage. Leaving an RDS cluster running accidentally is one of the most common causes of unexpected AWS bills.

**Dependencies:** The RDS subnet group cannot be deleted until the cluster is fully deleted.

**Verify:** RDS cluster and all instances show "Deleted" or no longer appear.

---

### Step 6: Delete the RDS Subnet Group

**What to do:** RDS → Subnet Groups → Select the WordPress subnet group → Delete

**Why:** Cleanup. Cannot be deleted while an RDS instance uses it.

**Verify:** Subnet group no longer appears.

---

### Step 7: Delete the EFS File System

**What to do:**
1. EFS → File Systems → Select `Wordpress-EFS`
2. First delete all **Mount Targets** (under the "Network" tab)
3. Wait for mount targets to be deleted
4. Then delete the file system

**Why:** EFS charges per GB stored. Mount targets create network interfaces in subnets that will block subnet/VPC deletion.

**Dependencies:** Mount targets must be deleted before the file system. Network interfaces created by mount targets must be released.

**Verify:** EFS file system no longer appears. No orphan network interfaces remain in the subnets.

---

### Step 8: Delete NAT Gateways

**What to do:** VPC → NAT Gateways → Select each → Actions → Delete

**Why:** NAT Gateways are the most expensive resource in this project (~$32.85/month each). They charge per hour even with zero traffic. This is the single most impactful deletion for cost savings.

**Wait time:** NAT Gateways take 1-5 minutes to fully delete and release their network interfaces.

**Verify:** Both NAT Gateways show "Deleted."

---

### Step 9: Release Elastic IPs

**What to do:** VPC → Elastic IPs → Select any EIPs that were used by NAT Gateways → Actions → Release

**Why:** An Elastic IP that is allocated but not attached to a running resource costs **$0.005/hr** ($3.60/month). After deleting NAT Gateways, their associated EIPs become unattached and start incurring charges.

**Verify:** No Elastic IPs remain in the "Allocated" state (unless they are attached to running resources you intend to keep).

---

### Step 10: Delete Security Groups

**What to do:** VPC → Security Groups → Delete custom security groups (ALB SG, EC2 SG, RDS SG, EFS SG)

**Why:** Security groups cannot be deleted while resources reference them. Since we have already deleted all resources above, these should now be deletable. The default SG cannot be deleted (and that is fine).

**Order:** Delete in reverse dependency order:
1. EFS SG
2. RDS SG
3. EC2 SG
4. ALB SG

**Verify:** Only the default security group remains.

---

### Step 11: Delete the VPC

**What to do:** VPC → Your VPCs → Select the WordPress VPC → Actions → Delete VPC

**Why:** This is the final cleanup step. AWS will attempt to delete the VPC and all remaining child resources (subnets, route tables, internet gateway, NACLs).

**Dependencies that may block deletion:**
- Network interfaces that were not released (check under EC2 → Network Interfaces)
- Security groups still referencing each other
- Subnets that still contain resources

**If deletion fails:** Check the error message. It will tell you which resource is blocking. Delete that resource first, then retry.

**Verify:** VPC no longer appears in the VPC Dashboard.

---

### Step 12: Remove Unused IAM Resources

**What to do:** IAM → Roles → Delete any role created specifically for this project (e.g., the EC2 SSM role)

**Why:** IAM roles do not incur charges, but orphaned roles with broad permissions are a security risk. Clean up for hygiene.

**Verify:** No project-specific IAM roles remain.

---

## Post-Cleanup Verification Checklist

### Check for Remaining EC2 Instances
- EC2 → Instances → Filter by the project VPC or tags
- Ensure all instances are "Terminated" (terminated instances disappear within an hour)
- Check **all regions** — not just the project region

### Check for Remaining Network Interfaces
- EC2 → Network Interfaces → Filter by project VPC
- Delete any orphaned interfaces (these block VPC deletion)
- Common culprits: EFS mount target interfaces, ALB interfaces

### Check for Remaining Snapshots
- EC2 → Snapshots → Check for any snapshots created during the project
- RDS automated backups may generate snapshots
- Delete unneeded snapshots to avoid storage charges

### Check for Remaining EBS Volumes
- EC2 → Volumes → Check for any volumes in "Available" state
- EC2 root volumes are usually deleted on termination, but additional volumes may persist
- Delete volumes in "Available" state that are no longer needed

### Check for Remaining S3 Buckets
- S3 → Check for any buckets created for ALB logs or backups
- Empty and delete unneeded buckets

### Check for IAM Resources
- IAM → Roles, Policies → Remove project-specific items
- IAM → Instance Profiles → Remove orphaned profiles

---

## Confirming the Account Is Clean

1. **AWS Billing Dashboard:** Check the "Cost Explorer" or "Bills" page. Look for any line items related to the project services.
2. **AWS Resource Groups:** Use Tag Editor to search for any remaining resources tagged with your project name.
3. **Trusted Advisor:** Check for idle resources and unused EIPs.
4. **Set a billing alert:** Create a budget alarm in AWS Budgets for $1 or $5. If anything is still running, you will be notified before it becomes expensive.

---

## Quick Reference: What Keeps Charging After You Think You Have Cleaned Up

| Resource | Typical monthly cost if forgotten |
|---|---|
| NAT Gateway (each) | ~$32.85 |
| ALB | ~$16.43 |
| RDS Aurora (2 instances) | ~$49.64 |
| EC2 t3.micro (each) | ~$7.59 |
| Elastic IP (unattached) | ~$3.60 |
| EBS Volume (unattached, 30GB) | ~$3.00 |
| EFS (per GB stored) | ~$0.30/GB |

**The most commonly forgotten items are: NAT Gateway, Elastic IP, and EBS snapshots.**
