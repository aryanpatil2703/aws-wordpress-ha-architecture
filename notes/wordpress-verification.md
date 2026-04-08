# WordPress Verification Checklist — Highly Available WordPress on AWS

> A checklist for verifying every aspect of the live WordPress deployment. Use this to confirm the project works correctly before submission or demonstration.

---

## 1. ALB DNS Opens the Site

**Check:** Open the ALB DNS name in a browser (e.g., `http://wordpress-alb-xxxx.ap-south-1.elb.amazonaws.com`)

**Why it matters:** This confirms end-to-end connectivity — DNS resolution, Internet Gateway, ALB routing, EC2 processing, and RDS/EFS connectivity. If the site loads, the entire stack is working.

**Success looks like:** The WordPress home page or the WordPress installation wizard appears.

**Failure means:** One or more layers have a misconfiguration — check ALB status, target group health, security groups, and route tables. Refer to `troubleshooting-notes.md`.

---

## 2. /phpinfo.php Works

**Check:** Navigate to `http://<ALB-DNS>/phpinfo.php`

**Why it matters:** This confirms that Apache is serving pages, PHP is installed and configured, and the web server is processing dynamic content. It also reveals the PHP version, loaded modules, and server configuration — useful for debugging.

**Success looks like:** A purple/blue PHP info page showing PHP Version 8.5.3 (or similar), with `mysqli`, `pdo_mysql`, and other extensions listed.

**Failure means:**
- If 404: The `phpinfo.php` file does not exist in `/var/www/html`
- If blank page: PHP is not processing correctly (check `php-fpm` service)
- If connection refused: Apache is not running

---

## 3. /wp-admin Opens Correctly

**Check:** Navigate to `http://<ALB-DNS>/wp-admin`

**Why it matters:** This confirms that WordPress core files are intact, the database connection is working (WordPress needs DB access to render the admin login page), and URL routing is functioning correctly.

**Success looks like:** The WordPress login page appears with username and password fields.

**Failure means:**
- If 404: WordPress files may not be in the web root or EFS is not mounted
- If redirect loop: The `siteurl` in `wp_options` may not match the ALB DNS
- If database error: RDS connectivity issue

---

## 4. Login Succeeds

**Check:** Log in with the admin credentials created during WordPress setup.

**Why it matters:** This confirms that the authentication system is working, which requires both read and write access to the database (WordPress checks the hashed password in `wp_users` and creates a session entry).

**Success looks like:** You reach the WordPress Dashboard showing the admin panels (Posts, Media, Pages, etc.).

**Failure means:**
- If "incorrect password": Verify credentials or reset via the database
- If "cookies are blocked": Session/cookie issue, often related to the URL configuration

---

## 5. Creating a Blog Post Works

**Check:** Go to Posts → Add Post → Write a title and some content → Click "Publish."

**Why it matters:** This verifies **write access to the RDS database.** The post title, content, and metadata are stored in the `wp_posts` and `wp_postmeta` tables. If this works, EC2-to-RDS connectivity is confirmed for both reads and writes.

**Success looks like:** The post is published. Visiting the site root or the post's permalink shows the new post.

**Failure means:**
- If "Could not save post": Database write failure — check RDS endpoint (must be Writer, not Reader)
- If 500 error: PHP or database connection issue
- If post saves but does not appear on the front page: Check post status (should be "Publish")

---

## 6. Uploading an Image Works

**Check:** Go to Media → Add New → Upload an image file (e.g., a JPEG or PNG).

**Why it matters:** This verifies **write access to EFS.** WordPress stores uploaded files in `/var/www/html/wp-content/uploads/`. Since this directory lives on the shared EFS volume, a successful upload confirms that:
1. EFS is mounted
2. Apache has write permissions to the EFS mount
3. The file system is functioning correctly

**Success looks like:** The image uploads, a thumbnail is generated, and the image appears in the Media Library.

**Failure means:**
- If "Unable to create directory": EFS is not mounted or permissions are wrong
- If upload succeeds but image is broken: The uploads directory path may be incorrect
- If upload is slow: EFS throughput or network performance issue

---

## 7. Uploaded Media Persists

**Check:** After uploading an image, terminate one EC2 instance. Wait for the ASG to launch a replacement. Then verify the image still appears in the Media Library.

**Why it matters:** This is the **critical high-availability test.** It proves that:
- EFS is truly shared (not local storage)
- Data persists across instance replacement
- The ASG + ALB combo provides seamless failover

**Success looks like:** The new EC2 instance boots, mounts EFS, joins the target group, and the image uploaded earlier is still present and visible.

**Failure means:**
- If media is missing: Uploads went to local disk instead of EFS. Check if EFS was mounted before WordPress was installed.
- If site is down after instance replacement: ASG may not be configured correctly, or the new instance failed to bootstrap.

---

## 8. Posts Are Stored in RDS

**Check:** Connect to the RDS database via MySQL CLI from an EC2 instance and run:

```sql
SELECT ID, post_title, post_status FROM wp_posts WHERE post_type = 'post';
```

**Why it matters:** This confirms that the post you created in the WordPress UI is actually stored in the RDS database — not in a local SQLite file or some other local storage mechanism. It also verifies that the EC2 instance is connected to the correct RDS endpoint.

**Success looks like:** The query returns your test post with status "publish."

**Failure means:** If the post does not appear, WordPress may be connected to a different database or the Writer endpoint may be incorrect.

---

## 9. Site Remains Available When One EC2 Instance Changes

**Check:** 
1. Note the current ALB DNS response (site loads normally)
2. Go to EC2 → Instances → Select one instance → Terminate it
3. Immediately refresh the ALB DNS in the browser
4. Continue refreshing periodically over the next 2-5 minutes

**Why it matters:** This is the **high availability demonstration.** It proves that:
- The ALB detects the failed instance and stops routing traffic to it
- The remaining healthy instance handles all requests
- The ASG detects the terminated instance and launches a replacement
- The new instance bootstraps, mounts EFS, connects to RDS, and joins the target group
- The site was never fully down — users experience no outage

**Success looks like:** The site continues to load during the entire process. After 2-3 minutes, the ASG shows 2 healthy instances again.

**Failure means:**
- If site goes down: Only one instance was running, or the remaining instance has issues
- If new instance does not appear: Check ASG configuration and Launch Template
- If new instance is "unhealthy": Check user-data script and cloud-init logs

---

## 10. Site Behaves Correctly Behind the Load Balancer

**Check:** Perform multiple actions in sequence:
1. Login to wp-admin
2. Create a post
3. Upload media
4. Edit a post
5. View the public site

**Why it matters:** The ALB distributes requests across multiple EC2 instances. Different requests from the same user may be served by different instances. This check confirms that:
- WordPress sessions work across instances (or the ALB is using sticky sessions)
- File uploads on one instance are visible from another (EFS)
- Database writes on one instance are readable from another (RDS)
- There are no instance-specific state issues

**Success looks like:** All actions complete normally without errors, 404s, or inconsistent data.

**Failure means:**
- If login drops: Session cookies may not work across instances. Consider enabling ALB sticky sessions.
- If uploaded images vanish on page refresh: Different instances are serving the request and EFS is not mounted on all of them.
- If post content is inconsistent: Check that all instances point to the same RDS Writer endpoint.

---

## Verification Summary Table

| # | Check | Tests | Pass Criteria |
|---|---|---|---|
| 1 | ALB DNS loads site | Network, ALB, EC2 | WordPress page renders |
| 2 | /phpinfo.php works | Apache, PHP | PHP info table renders |
| 3 | /wp-admin opens | WordPress, RDS | Login page renders |
| 4 | Login succeeds | Auth, DB read | Dashboard appears |
| 5 | Create post | DB write | Post is published |
| 6 | Upload image | EFS write | Image in media library |
| 7 | Media persists | EFS shared | Present after instance replace |
| 8 | Post in RDS | DB verification | SQL query returns post |
| 9 | Instance failover | HA, ASG, ALB | Site stays up |
| 10 | Multi-instance behavior | Session, EFS, RDS | All actions consistent |
