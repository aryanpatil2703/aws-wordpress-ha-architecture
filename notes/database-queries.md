# Database Queries — WordPress MySQL Reference

> Useful read-only SQL queries for verifying and inspecting the WordPress database. All queries are safe to run — they do not modify any data.

---

## Connecting to the Database

From an EC2 instance (via Session Manager):

```bash
mysql -h <WRITER-ENDPOINT> -u <username> -p <database_name>
```

Replace `<WRITER-ENDPOINT>` with the RDS Writer endpoint, `<username>` with your database user, and `<database_name>` with the WordPress database name.

---

## 1. Show All Tables

```sql
SHOW TABLES;
```

**What it returns:** A list of all tables in the WordPress database.

**When useful:** To verify that WordPress was installed correctly. A fresh WordPress installation creates 12 core tables.

**Expected output:** You should see tables like `wp_posts`, `wp_users`, `wp_options`, `wp_comments`, `wp_terms`, `wp_termmeta`, `wp_term_relationships`, `wp_term_taxonomy`, `wp_postmeta`, `wp_commentmeta`, `wp_usermeta`, and `wp_links`.

---

## 2. Inspect the wp_posts Table

```sql
SELECT ID, post_title, post_status, post_type, post_date
FROM wp_posts
ORDER BY post_date DESC
LIMIT 20;
```

**What it returns:** The 20 most recent entries in the posts table, including their title, status (publish, draft, trash), type (post, page, attachment, revision), and date.

**When useful:** To verify that posts are being saved to RDS. After creating a blog post in WordPress, it should appear here.

**Expected output:** At minimum, you should see the default "Hello world!" post and a "Sample Page."

---

## 3. Show Only Published Posts

```sql
SELECT ID, post_title, post_date, post_type
FROM wp_posts
WHERE post_status = 'publish'
AND post_type = 'post'
ORDER BY post_date DESC;
```

**What it returns:** Only blog posts that are published and visible on the site.

**When useful:** To confirm that the posts displayed on the WordPress front-end match what is in the database.

**Expected output:** Should include "Hello world!" and any test posts you created.

---

## 4. Inspect the wp_users Table

```sql
SELECT ID, user_login, user_email, user_registered, user_status
FROM wp_users;
```

**What it returns:** All registered WordPress users, their login names, email addresses, registration dates, and status.

**When useful:** To verify the admin user was created during WordPress setup. Also useful for checking if any unauthorized users were added.

**Expected output:** At least one user — the admin account you created during the WordPress installation wizard.

> **Note:** This query does not expose passwords. WordPress stores passwords as salted hashes, not plaintext.

---

## 5. Inspect the wp_options Table

```sql
SELECT option_name, option_value
FROM wp_options
WHERE option_name IN ('siteurl', 'home', 'blogname', 'blogdescription', 'admin_email', 'template', 'stylesheet')
ORDER BY option_name;
```

**What it returns:** Key WordPress settings including the site URL, home URL, site title, description, admin email, and active theme.

**When useful:** To verify that the site URL matches the ALB DNS name. If the site URL is wrong, WordPress will redirect incorrectly or fail to load styles and assets.

**Expected output:**
- `siteurl` and `home` should contain the ALB DNS name (e.g., `http://wordpress-alb-xxxx.ap-south-1.elb.amazonaws.com`)
- `blogname` should be your site title
- `template` and `stylesheet` should match the active theme

---

## 6. Identify Post Revisions

```sql
SELECT ID, post_title, post_parent, post_date
FROM wp_posts
WHERE post_type = 'revision'
ORDER BY post_date DESC
LIMIT 10;
```

**What it returns:** Post revisions — WordPress automatically saves revisions each time a post is updated. The `post_parent` field links the revision to the original post.

**When useful:** To understand why the `wp_posts` table has more rows than expected. Revisions can accumulate quickly.

**Expected output:** Multiple revision entries for each post that was edited.

---

## 7. Identify Attachments (Media Uploads)

```sql
SELECT ID, post_title, post_mime_type, guid, post_date
FROM wp_posts
WHERE post_type = 'attachment'
ORDER BY post_date DESC;
```

**What it returns:** All media files uploaded through WordPress (images, PDFs, videos). Shows the file name, MIME type, and URL (guid).

**When useful:** To verify that media uploads are being recorded in the database. The actual files are stored on EFS, but the metadata is in RDS.

**Expected output:** One entry for each file uploaded through the WordPress media library. The `guid` should contain a URL path under `wp-content/uploads/`.

---

## 8. Count Posts by Type

```sql
SELECT post_type, post_status, COUNT(*) AS total
FROM wp_posts
GROUP BY post_type, post_status
ORDER BY post_type, post_status;
```

**What it returns:** A summary of all content in the database, grouped by type (post, page, attachment, revision, nav_menu_item) and status (publish, draft, inherit, trash).

**When useful:** To get a quick overview of the database content. Helpful during demos to show that the database is actively being used.

**Expected output:** A table showing the distribution of content. A typical fresh install has a handful of posts, pages, and revisions.

---

## 9. Find Recently Published Posts

```sql
SELECT ID, post_title, post_date, post_status
FROM wp_posts
WHERE post_status = 'publish'
AND post_type IN ('post', 'page')
AND post_date >= DATE_SUB(NOW(), INTERVAL 7 DAY)
ORDER BY post_date DESC;
```

**What it returns:** Posts and pages published in the last 7 days.

**When useful:** To quickly see what was recently created during the project demo.

**Expected output:** Any test posts or pages you created during the project.

---

## 10. View Post Titles and Status

```sql
SELECT ID, post_title, post_status, post_type, post_author
FROM wp_posts
WHERE post_type IN ('post', 'page')
ORDER BY ID;
```

**What it returns:** A clean list of all posts and pages with their status and author ID.

**When useful:** A general-purpose query for reviewing all content in the database at a glance.

**Expected output:** All posts and pages with their current status (publish, draft, trash).

---

## Quick Reference: WordPress Post Statuses

| Status | Meaning |
|---|---|
| `publish` | Visible on the site |
| `draft` | Saved but not published |
| `pending` | Awaiting editorial review |
| `private` | Only visible to admins |
| `trash` | In the trash bin |
| `inherit` | Used for revisions and attachments |
| `auto-draft` | Auto-saved but never manually saved |

---

## Quick Reference: WordPress Post Types

| Type | Meaning |
|---|---|
| `post` | Blog post |
| `page` | Static page |
| `attachment` | Media file (image, PDF, etc.) |
| `revision` | Historical version of a post |
| `nav_menu_item` | Navigation menu entry |
| `custom_css` | Custom CSS added via Customizer |
| `customize_changeset` | Customizer changeset |
