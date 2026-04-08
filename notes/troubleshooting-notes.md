# Troubleshooting Notes — Highly Available WordPress on AWS

> Real problems encountered and solutions discovered during this project. Written as engineer notes, not generic FAQ answers.

---

## 1. WordPress Site Does Not Open from ALB DNS

**Symptoms:** Browser shows "This site can't be reached" or times out when accessing the ALB DNS name.

**Probable causes:**
- ALB is not in "Active" state
- ALB is in private subnets instead of public subnets
- ALB security group does not allow inbound HTTP (port 80) from `0.0.0.0/0`
- Internet Gateway is not attached to the VPC
- Public route table does not have a route to the IGW
- Public subnets are not associated with the public route table

**How to diagnose:**
1. Check ALB state in EC2 → Load Balancers → verify "Active"
2. Confirm ALB is in public subnets
3. Check ALB security group → Inbound rules → port 80 from `0.0.0.0/0`
4. Check VPC → Internet Gateways → confirm attached
5. Check Route Tables → public RT → verify `0.0.0.0/0 → igw-xxxx`

**How to fix:** Correct the specific misconfiguration identified above.

**Verify fix:** Refresh the ALB DNS URL in the browser.

---

## 2. Target Group Health Checks Fail

**Symptoms:** ALB target group shows all instances as "unhealthy." WordPress does not load.

**Probable causes:**
- Apache (httpd) is not running on the EC2 instances
- Health check path does not exist or returns non-200 status
- EC2 security group does not allow HTTP (port 80) from the ALB security group
- WordPress is not installed yet (user-data script failed or is still running)

**How to diagnose:**
1. Connect to the instance via Session Manager
2. Run `systemctl status httpd` — check if Apache is running
3. Run `curl -I http://localhost` — check the HTTP response
4. Check EC2 security group → Inbound → port 80 from ALB SG
5. Check `/var/log/cloud-init-output.log` for user-data script errors

**How to fix:**
- If Apache is not running: `sudo systemctl start httpd`
- If SG is wrong: Add inbound rule for port 80 from ALB SG
- If WordPress is missing: Check EFS mount and re-run WordPress download

**Verify fix:** Target group shows instances as "Healthy" within 30-60 seconds.

---

## 3. phpinfo Page Does Not Load

**Symptoms:** Navigating to `/phpinfo.php` returns a 404 or blank page.

**Probable causes:**
- The `phpinfo.php` file does not exist in `/var/www/html`
- PHP is not installed or the PHP-FPM service is not running
- Apache is not configured to process `.php` files

**How to diagnose:**
1. Session Manager into the instance
2. Check if file exists: `ls -la /var/www/html/phpinfo.php`
3. Check PHP installation: `php -v`
4. Check PHP-FPM: `systemctl status php-fpm`

**How to fix:**
- Create the file: `echo '<?php phpinfo(); ?>' | sudo tee /var/www/html/phpinfo.php`
- Install PHP if missing: `sudo dnf install -y php php-fpm php-mysqli`
- Start PHP-FPM: `sudo systemctl start php-fpm`
- Restart Apache: `sudo systemctl restart httpd`

**Verify fix:** `/phpinfo.php` renders the PHP info table.

---

## 4. EC2 Instance Cannot Connect to RDS

**Symptoms:** WordPress shows "Error establishing a database connection." MySQL CLI from EC2 cannot connect to the RDS endpoint.

**Probable causes:**
- Wrong RDS endpoint in wp-config.php or user-data script
- Using the Reader endpoint instead of the Writer endpoint
- RDS security group does not allow inbound MySQL (3306) from the EC2 SG
- RDS is not in "Available" state
- DNS resolution is disabled in the VPC (RDS endpoint won't resolve)

**How to diagnose:**
1. From EC2 via Session Manager:
   ```bash
   mysql -h <WRITER-ENDPOINT> -u <username> -p
   ```
2. If connection times out: security group issue
3. If "could not resolve host": DNS issue
4. Check RDS Console → Connectivity → Writer Endpoint

**How to fix:**
- Verify and correct the RDS endpoint in wp-config.php
- Ensure the RDS SG allows 3306 from EC2 SG
- Enable DNS resolution and DNS hostnames in VPC settings

**Verify fix:** `mysql` CLI connects successfully. WordPress loads without database errors.

---

## 5. EFS Not Mounting Properly

**Symptoms:** `/var/www/html` is empty. Apache serves a default test page instead of WordPress. `df -h` does not show the EFS mount.

**Probable causes:**
- EFS mount targets do not exist in the application subnets
- EFS security group does not allow NFS (2049) from EC2 SG
- Wrong EFS ID in the user-data script
- `amazon-efs-utils` package is not installed
- DNS resolution is disabled in the VPC

**How to diagnose:**
1. From EC2: `df -h | grep efs` — if empty, EFS is not mounted
2. Try manual mount: `sudo mount -t nfs4 -o nfsvers=4.1 <EFS-DNS>:/ /var/www/html`
3. Check error messages
4. Verify mount targets in EFS Console
5. Verify EFS security group rules

**How to fix:**
- Create mount targets in the correct subnets with the correct SG
- Install EFS utilities: `sudo dnf install -y amazon-efs-utils`
- Correct the EFS ID in the mount command
- Re-mount: `sudo mount -a`

**Verify fix:** `df -h` shows the EFS mount. WordPress files appear in `/var/www/html`.

---

## 6. WordPress Posts Are Not Saved

**Symptoms:** Creating or editing a post fails silently or shows a database error.

**Probable causes:**
- The RDS Writer endpoint is not being used (Reader endpoint is read-only for Aurora)
- Database user does not have write permissions
- RDS storage is full

**How to diagnose:**
1. Check wp-config.php for the `DB_HOST` value
2. Compare it with the Writer endpoint in the RDS Console
3. Try an INSERT from the MySQL CLI
4. Check RDS storage metrics in CloudWatch

**How to fix:**
- Update wp-config.php to use the Writer endpoint
- If permissions are wrong, grant appropriate privileges

**Verify fix:** Create a new post in WordPress. It saves and appears in the posts list.

---

## 7. Images / Media Do Not Persist

**Symptoms:** Uploaded images appear after upload but disappear later or are not visible from other EC2 instances.

**Probable causes:**
- EFS is not mounted. Uploads went to the instance's local disk instead of the shared EFS volume.
- File permissions prevent Apache from writing to the EFS mount.

**How to diagnose:**
1. Upload an image from WordPress
2. SSH/SSM into the instance: `ls -la /var/www/html/wp-content/uploads/`
3. Check if EFS is mounted: `df -h | grep nfs`
4. Check from a different instance — if the image is not there, EFS is not shared

**How to fix:**
- Mount EFS before WordPress is installed/operational
- Fix permissions: `sudo chown -R apache:apache /var/www/html`

**Verify fix:** Upload an image. Check it from both EC2 instances. It should appear on both.

---

## 8. Session Manager Does Not Connect to Private EC2

**Symptoms:** "Start session" button is grayed out or session fails to open.

**Probable causes:**
- EC2 instance does not have an IAM role with the `AmazonSSMManagedInstanceCore` policy
- SSM Agent is not running on the instance
- The instance has no outbound internet access (no NAT Gateway route)
- SSM endpoints are not reachable

**How to diagnose:**
1. Check IAM role attached to the instance
2. Check NAT Gateway routing for the subnet
3. From another method of access (if available): `systemctl status amazon-ssm-agent`

**How to fix:**
- Attach an IAM role with `AmazonSSMManagedInstanceCore` policy via the Launch Template
- Ensure the private subnet route table routes `0.0.0.0/0` to the NAT Gateway
- Restart SSM agent: `sudo systemctl restart amazon-ssm-agent`

**Verify fix:** Session Manager connects successfully in the AWS Console.

---

## 9. WordPress Admin `/wp-admin` Does Not Open

**Symptoms:** Visiting `/wp-admin` shows a 404, redirects endlessly, or shows a white screen.

**Probable causes:**
- WordPress is not fully installed yet
- Apache `mod_rewrite` is not enabled
- `.htaccess` file has incorrect permissions
- The Site URL or WordPress URL in the database points to a wrong address

**How to diagnose:**
1. Check if WordPress files exist: `ls /var/www/html/wp-admin/`
2. Check Apache error logs: `sudo tail -50 /var/log/httpd/error_log`
3. Check wp-options in the database for `siteurl` and `home`

**How to fix:**
- Complete the WordPress installation wizard first
- Fix file permissions: `sudo chown -R apache:apache /var/www/html`
- If URL is wrong in the DB, update it via MySQL CLI

**Verify fix:** `/wp-admin` loads the login page.

---

## 10. MySQL Client Not Installed on EC2

**Symptoms:** Running `mysql` command returns "command not found."

**Probable cause:** The user-data script did not install the MariaDB client package.

**How to fix:**
```bash
sudo dnf install -y mariadb105
```

**Verify fix:** `mysql --version` returns version info.

---

## 11. Wrong RDS Endpoint Used

**Symptoms:** Database operations are intermittent or writes fail.

**Probable cause:** The wp-config.php `DB_HOST` is set to the Reader endpoint or the cluster endpoint instead of the Writer endpoint.

**How to diagnose:**
- RDS Console → Cluster → Check both endpoints
- The Writer endpoint typically looks like: `wordpress-db.cluster-xxxx.ap-south-1.rds.amazonaws.com`
- The Reader endpoint has `cluster-ro` in the name

**How to fix:**
- Update `DB_HOST` in `/var/www/html/wp-config.php` to use the Writer endpoint

**Verify fix:** WordPress writes (new posts, settings changes) work correctly.

---

## 12. Security Group Misconfiguration Between Layers

**Symptoms:** Connectivity works between some layers but not others. Common pattern: ALB can reach EC2 but EC2 cannot reach RDS.

**How to diagnose systematically:**
1. **ALB → EC2:** EC2 SG must allow port 80 from ALB SG
2. **EC2 → RDS:** RDS SG must allow port 3306 from EC2 SG
3. **EC2 → EFS:** EFS SG must allow port 2049 from EC2 SG

Check each security group rule and confirm the source is the correct security group (not an IP address or `0.0.0.0/0` for internal services).

**How to fix:** Edit the specific security group inbound rules.

**Verify fix:** Test the connection that was failing.

---

## 13. Route Table / NAT Gateway Misconfiguration

**Symptoms:** EC2 instances in private subnets cannot reach the internet. User-data script fails to download packages. `dnf update` times out.

**How to diagnose:**
1. Check the route table associated with the private subnet
2. It should have `0.0.0.0/0 → nat-xxxx`
3. Check that the NAT Gateway is in a public subnet
4. Check that the NAT Gateway's subnet has a route to the IGW

**How to fix:**
- Add or correct the `0.0.0.0/0 → nat-xxxx` route in the private route table
- If the NAT Gateway is in the wrong subnet, delete it and create a new one in a public subnet

**Verify fix:** From EC2 (via SSM): `curl -I https://www.google.com` — should return a 200 response.

---

## 14. Apache or PHP Service Issues

**Symptoms:** Site returns 500 Internal Server Error, or Apache test page appears instead of WordPress.

**How to diagnose:**
```bash
sudo systemctl status httpd
sudo systemctl status php-fpm
sudo tail -100 /var/log/httpd/error_log
```

**How to fix:**
```bash
sudo systemctl restart httpd
sudo systemctl restart php-fpm
```

If PHP modules are missing:
```bash
sudo dnf install -y php php-fpm php-mysqli php-json php-devel
sudo systemctl restart httpd php-fpm
```

**Verify fix:** `curl -I http://localhost` returns 200. WordPress loads in the browser.

---

## 15. Permission Problems in `/var/www/html`

**Symptoms:** WordPress shows "Could not create directory," media upload fails, plugin installation fails.

**Probable cause:** The Apache user (`apache`) does not have write access to the web root or EFS-mounted directory.

**How to fix:**
```bash
sudo chown -R apache:apache /var/www/html
sudo chmod -R 755 /var/www/html
```

**Verify fix:** Upload an image in WordPress. Install a plugin. Both should succeed.

---

## Things I Learned While Debugging

1. **Always check `cloud-init-output.log` first.** When an EC2 instance launches and something is wrong, the user-data script output is in `/var/log/cloud-init-output.log`. This log tells you exactly what succeeded and what failed during bootstrap.

2. **Security group issues are silent.** When a security group blocks traffic, there is no error message — the connection simply times out. This makes SG issues look like service failures. Always check SGs when connections time out.

3. **The order of operations matters.** EFS must be mounted before WordPress is installed. If WordPress is installed to the local disk first and then EFS is mounted, the mount will overlay the local directory and WordPress will appear missing.

4. **DNS resolution in the VPC is not optional.** Both "DNS resolution" and "DNS hostnames" must be enabled in VPC settings. Without them, RDS endpoints and EFS DNS names will not resolve, and connections will fail with "could not resolve host."

5. **NAT Gateway is not instant.** After creating a NAT Gateway, it takes 1-2 minutes to become "Available." If the user-data script runs before the NAT Gateway is ready, package downloads will fail. In practice, however, the ASG launches instances after the infrastructure is fully built, so this is mainly a concern during initial testing.

6. **Writer vs Reader endpoint is a critical distinction.** Aurora has separate endpoints. WordPress needs the Writer endpoint for all operations. Using the Reader endpoint causes silent write failures that are confusing to debug.

7. **EFS permissions are tricky.** EFS respects standard Linux permissions. If the first instance creates files as `root`, subsequent instances running as `apache` may not be able to write. Always set ownership to `apache:apache` consistently.

8. **Health check path matters.** If the ALB health check path returns 302 (redirect) instead of 200, the instance is marked "unhealthy." WordPress often redirects `/` to `/wp-admin/install.php` during initial setup. Using `/phpinfo.php` or the WordPress setup page as the health check can avoid this.
