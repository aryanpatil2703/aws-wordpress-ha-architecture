#!/bin/bash

#Replce the Variables with your own values
# ========================
# VARIABLES
# ========================
DB_NAME="[DB_NAME]"
DB_USERNAME="[DB_USERNAME]"
DB_PASSWORD="[PASSWORD]"
DB_HOST="[DB_HOST]"
EFS_FS_ID="[EFS_FS_ID]"

# ========================
# UPDATE SYSTEM
# ========================
dnf update -y

# ========================
# INSTALL PACKAGES
# ========================
dnf install -y httpd wget php-fpm php-mysqli php-json php amazon-efs-utils

# ========================
# START APACHE
# ========================
systemctl start httpd
systemctl enable httpd

# ========================
# CREATE MOUNT POINT
# ========================
mkdir -p /var/www/html/wp-content

# ========================
# MOUNT EFS
# ========================
mount -t efs $EFS_FS_ID:/ /var/www/html/wp-content

# ========================
# INSTALL WORDPRESS
# ========================
cd /var/www
wget https://wordpress.org/latest.tar.gz
tar -xzf latest.tar.gz

cp wordpress/wp-config-sample.php wordpress/wp-config.php
rm -f latest.tar.gz

# ========================
# MOVE FILES TO WEB ROOT
# ========================
cp -rn wordpress/* /var/www/html/

# ========================
# CONFIGURE DATABASE
# ========================
sed -i "s/database_name_here/$DB_NAME/g" /var/www/html/wp-config.php
sed -i "s/username_here/$DB_USERNAME/g" /var/www/html/wp-config.php
sed -i "s/password_here/$DB_PASSWORD/g" /var/www/html/wp-config.php
sed -i "s/localhost/$DB_HOST/g" /var/www/html/wp-config.php

# ========================
# ENABLE .HTACCESS
# ========================
sed -i '/<Directory "\/var\/www\/html">/,/<\/Directory>/ s/AllowOverride None/AllowOverride All/' /etc/httpd/conf/httpd.conf

# ========================
# CREATE PHP INFO FILE
# ========================
echo "<?php phpinfo(); ?>" > /var/www/html/phpinfo.php

# ========================
# FIX PERMISSIONS
# ========================
chown -R apache:apache /var/www

# ========================
# RESTART APACHE
# ========================
systemctl restart httpd