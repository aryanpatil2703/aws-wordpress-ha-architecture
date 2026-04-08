# Cost Notes — Highly Available WordPress on AWS

> An honest breakdown of what costs money in this project and how to minimize the bill.

---

## Cost Overview

This project uses several AWS services, each with its own pricing model. Some are free-tier eligible, some have recurring hourly charges, and some charge based on usage. Understanding where the money goes is essential for avoiding surprise bills.

---

## Service-by-Service Cost Breakdown

### Amazon VPC — Free
The VPC itself, subnets, route tables, internet gateway, and security groups are **free**. There is no charge for creating or maintaining these networking constructs.

### EC2 Instances — Low Cost (Free Tier Eligible)
- **t3.micro** instances are free-tier eligible for the first 12 months (750 hours/month per account).
- This project uses 2 instances, so the combined hours (2 × 730 hrs/month ≈ 1,460 hrs) will exceed the free tier if both run continuously.
- Outside free tier: ~$0.0104/hr per t3.micro in ap-south-1 ≈ **$15/month for 2 instances**.

### Application Load Balancer — Moderate Cost
- **$0.0225/hr** base charge ≈ **$16.43/month** just for existing
- Plus **$0.008 per LCU-hour** based on traffic processed
- The ALB charges whether or not it receives any traffic — this is a fixed recurring cost

### NAT Gateway — Expensive
- **$0.045/hr** per NAT Gateway ≈ **$32.85/month each**
- This project uses 2 NAT Gateways = **~$65.70/month** just for NAT
- Plus **$0.045 per GB** of data processed
- **NAT Gateway is often the single most expensive resource in a dev/test environment.** It runs 24/7 and charges even when no data passes through it.

### Amazon RDS (Aurora MySQL) — Moderate to High Cost
- **db.t3.small** (used in this project): ~$0.034/hr ≈ **$24.82/month per instance**
- This project has 2 instances (Writer + Reader) = **~$49.64/month**
- Plus storage charges: $0.10/GB/month for Aurora storage
- Plus I/O charges and backup storage beyond the free allocation
- RDS is not free-tier eligible for Aurora. Standard MySQL RDS has a limited free tier.

### Amazon EFS — Low Cost (Usage-Based)
- **$0.30/GB/month** for Standard storage class
- WordPress core files are small (~60 MB), so the base cost is minimal
- Media uploads will increase storage over time
- Infrequent Access tier is cheaper at $0.025/GB/month
- EFS also charges for data transfer ($0.01/GB)

### Auto Scaling Group — Free (But the Instances Are Not)
- The ASG service itself has **no charge**
- The cost comes from the EC2 instances it launches
- If the ASG scales up to 4 instances, the EC2 bill doubles
- Important distinction: Auto Scaling does not cost money, the instances it creates cost money

### Elastic IP — Conditionally Free
- Free when attached to a running instance
- **$0.005/hr** when allocated but not attached to any instance — this catches people after they delete NAT Gateways but forget to release the EIP

---

## Why Costs Increase Quickly If Resources Are Left Running

The key cost drivers in this project run **per hour**:

| Resource | Hourly Cost | Monthly (Idle) |
|---|---|---|
| NAT Gateway × 2 | $0.090 | ~$65.70 |
| ALB × 1 | $0.0225 | ~$16.43 |
| RDS × 2 instances | $0.068 | ~$49.64 |
| EC2 × 2 instances | $0.0208 | ~$15.18 |
| **Total (approximate)** | **$0.2013/hr** | **~$146.95/month** |

This means leaving this project running idle for a month costs approximately **$147**. Over a weekend (48 hours): ~$9.66. These small amounts add up and are easy to forget.

---

## Why NAT Gateway Is Expensive

NAT Gateway is a managed, highly available service. AWS charges for the privilege of not having to manage your own NAT instance:

- It charges per hour regardless of traffic
- It charges per GB of data processed
- Two NAT Gateways (one per AZ for HA) double the cost
- In a dev/test environment where you only need the NAT for user-data bootstrap, you are paying $65+/month for something used for 5 minutes

**Alternative for cost saving:** Use a single NAT Gateway (accept reduced AZ redundancy for dev/test) or use NAT instances (t3.micro) instead.

---

## Why ALB Has a Recurring Cost

The ALB charges a base fee per hour that applies even when no traffic flows through it. LCU (Load Balancer Capacity Unit) charges add to this based on new connections, active connections, processed bytes, and rule evaluations. For a demo project with minimal traffic, the base hourly charge is the dominant cost.

---

## Why Deleting Resources After Testing Is Important

- AWS bills by the hour (or second for some services). Every hour a resource runs, it generates charges.
- Dev/test environments rarely need to run 24/7. Build, test, screenshot, and tear down.
- Forgetting a NAT Gateway or ALB for a week can cost $15-20 with zero actual usage.
- Forgetting an RDS cluster for a month can cost $50+.
- Unused Elastic IPs cost $3.60/month each.

---

## Cost-Saving Practices I Used or Considered

### What I Did
- **Used the smallest instance sizes:** t3.micro for EC2, db.t3.small for RDS — sufficient for a demo and keeps costs low.
- **Minimized resource count:** 2 EC2 instances (the minimum for HA), 2 RDS instances (required for Aurora Multi-AZ).
- **Deleted everything after testing:** Tore down the entire stack after capturing screenshots and verifying the project.
- **Monitored the billing dashboard:** Checked AWS Billing Console during the project to catch unexpected charges early.

### What I Considered for Further Savings
- **Single NAT Gateway:** Acceptable for dev/test — would save ~$32/month.
- **Scheduled scaling:** Scale ASG to 0 at night and back up in the morning (only if the project does not need 24/7 availability).
- **Standard RDS MySQL instead of Aurora:** The single-instance free tier for standard MySQL could save $50+/month.
- **NAT Instance instead of NAT Gateway:** A t3.micro NAT instance costs ~$7.50/month vs $32.85 for a NAT Gateway.
- **EFS Infrequent Access:** Automatically move files not accessed in 30 days to the cheaper IA tier.
- **Spot Instances:** Could reduce EC2 costs by 60-70% for non-production workloads, but adds complexity.

### What to Always Do
1. **Set billing alerts** in AWS Budgets (e.g., alert at $10, $25, $50).
2. **Check for idle resources** after every project session.
3. **Release Elastic IPs** that are no longer attached.
4. **Delete snapshots** that were created during testing.
5. **Empty and delete S3 buckets** if any were created.
6. **Check all regions** — sometimes resources are accidentally created in the wrong region and forgotten.
